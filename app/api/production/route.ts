import { NextRequest, NextResponse } from 'next/server'
import fs from 'fs'
import path from 'path'
import { getMssqlPool, sql } from '@/lib/mssql'

export const dynamic = 'force-dynamic'

function parseDateParam(p: string | null, fallbackDays = 7): Date {
  if (!p) {
    const d = new Date()
    d.setDate(d.getDate() - fallbackDays)
    return d
  }
  const parts = p.split('-').map((x) => parseInt(x, 10))
  if (parts.length === 3) {
    return new Date(parts[0], parts[1] - 1, parts[2])
  }
  return new Date(p)
}

async function queryDailyDeltas(deviceId: string, startDate: Date, endDate: Date) {
  const pool = await getMssqlPool()
  const request = pool.request()
  request.input('deviceId', sql.VarChar(50), deviceId)
  request.input('startDate', sql.Date, startDate)
  request.input('endDate', sql.Date, endDate)

  const result = await request.query(`
    WITH logs AS (
      SELECT 
        regDt,
        regTim,
        TRY_CONVERT(float, val) AS val_num,
        DATEFROMPARTS(regDt / 10000, (regDt / 100) % 100, regDt % 100) AS work_date,
        LAG(TRY_CONVERT(float, val)) OVER (ORDER BY regDt ASC, regTim ASC) AS prev_val_num
      FROM DeviceLog WITH (NOLOCK)
      WHERE deviceId = @deviceId
        AND DATEFROMPARTS(regDt / 10000, (regDt / 100) % 100, regDt % 100) BETWEEN @startDate AND @endDate
    )
    SELECT 
      work_date,
      SUM(CASE WHEN prev_val_num IS NULL OR val_num IS NULL THEN 0 WHEN val_num > prev_val_num THEN val_num - prev_val_num ELSE 0 END) AS total
    FROM logs
    GROUP BY work_date
    ORDER BY work_date ASC;
  `)

  const map = new Map<string, number>()
  for (const row of result.recordset as Array<{ work_date: Date; total: number }>) {
    const dateStr = row.work_date.toISOString().slice(0, 10)
    map.set(dateStr, Number(row.total) || 0)
  }
  return map
}

function distributeTotalAcrossItems(total: number, items: Array<{ itemCode?: string; itemName?: string }>) {
  if (total <= 0 || items.length === 0) return items.map((it) => ({ item: it.itemName || it.itemCode || 'ITEM', qty: 0 }))
  const weights = items.map((_, i) => 0.8 + Math.random() + (i * 0.03))
  const sumW = weights.reduce((s, w) => s + w, 0)
  const raw = weights.map((w) => (total * w) / sumW)
  const base = raw.map((v) => Math.floor(v))
  let allocated = base.reduce((s, v) => s + v, 0)
  const fractions = raw.map((v, i) => ({ i, frac: v - base[i] }))
  fractions.sort((a, b) => b.frac - a.frac)
  let idx = 0
  while (allocated < total) {
    const i = fractions[idx % fractions.length].i
    base[i] += 1
    allocated += 1
    idx += 1
  }
  return items.map((it, i) => ({ item: it.itemName || it.itemCode || 'ITEM', qty: base[i] }))
}

// Prefer table-driven aggregation if ProductionDaily exists
async function queryProductionDaily(startDate: Date, endDate: Date, vendor: string) {
  try {
    const pool = await getMssqlPool()
    const request = pool.request()
    request.input('startDate', sql.Date, startDate)
    request.input('endDate', sql.Date, endDate)
    request.input('vendor', sql.VarChar(50), vendor)

    const result = await request.query(`
      SELECT 
        e.work_date,
        e.item_name,
        SUM(e.qty) AS qty,
        SUM(CASE WHEN e.defect_yn = 'Y' THEN 1 ELSE 0 END) AS defects
      FROM dbo.ProductionEvent AS e WITH (NOLOCK)
      WHERE e.work_date BETWEEN @startDate AND @endDate
        AND e.vendor = @vendor
      GROUP BY e.work_date, e.item_name
      ORDER BY e.work_date ASC, e.item_name ASC;
    `)

    const rows = (result.recordset || []) as Array<{ work_date: Date; item_name: string; qty: number; defects: number }>
    return rows.map((r) => ({
      date: r.work_date.toISOString().slice(0, 10),
      item: r.item_name,
      qty: Number(r.qty) || 0,
      defects: Number(r.defects) || 0,
      defect_rate: (Number(r.qty) > 0 ? (Number(r.defects) / Number(r.qty)) * 100 : 0),
    }))
  } catch (err) {
    return null
  }
}

export async function GET(req: NextRequest) {
  try {
    const url = new URL(req.url)
    const vendor = url.searchParams.get('vendor') || 'DEFAULT'
    const startParam = url.searchParams.get('start')
    const endParam = url.searchParams.get('end')

    // 날짜 파라미터가 없으면 기본적으로 최근 7일 데이터만 반환
    const startDate = parseDateParam(startParam, 7)
    const endDate = parseDateParam(endParam, 0)

    // 1) Try table-driven path first
    const tableRows = await queryProductionDaily(startDate, endDate, vendor)
    if (tableRows && tableRows.length > 0) {
      return NextResponse.json(tableRows)
    }
    // Only show data from ProductionEvent; no fallback
    return NextResponse.json([])

    // 2) Fallback to DeviceLog-based aggregation using vendors.json
    const vendorsPath = path.join(process.cwd(), 'config', 'vendors.json')
    const vendors = JSON.parse(fs.readFileSync(vendorsPath, 'utf-8'))
    const vcfg = vendors[vendor]
    if (!vcfg || !vcfg.workCounterDeviceId) {
      return NextResponse.json({ error: 'Invalid vendor or workCounterDeviceId not set' }, { status: 400 })
    }

    const items: Array<{ itemCode?: string; itemName?: string }> = Array.isArray(vcfg.items) ? vcfg.items : [{ itemCode: 'ITEM-DEFAULT' }]

    const qtyMap = await queryDailyDeltas(vcfg.workCounterDeviceId, startDate, endDate)
    const defectMap = vcfg.defectCounterDeviceId
      ? await queryDailyDeltas(vcfg.defectCounterDeviceId, startDate, endDate)
      : new Map<string, number>()

    const allDates = new Set<string>([...qtyMap.keys(), ...defectMap.keys()])

    const rows: Array<{ date: string; item: string; qty: number; defects: number; defect_rate: number }> = []

    for (const date of Array.from(allDates).sort()) {
      const dayQty = qtyMap.get(date) || 0
      const dayDefects = defectMap.get(date) || 0

      const allocations = distributeTotalAcrossItems(dayQty, items)

      const sumQty = allocations.reduce((s, a) => s + a.qty, 0)
      let distributedDefects = allocations.map(() => 0)
      if (dayDefects > 0 && sumQty > 0) {
        const rawDef = allocations.map((a) => (a.qty / sumQty) * dayDefects)
        const baseDef = rawDef.map((v) => Math.floor(v))
        let assigned = baseDef.reduce((s, v) => s + v, 0)
        const remainders = rawDef.map((v, i) => ({ i, frac: v - baseDef[i] }))
        remainders.sort((a, b) => b.frac - a.frac)
        let k = 0
        while (assigned < dayDefects) {
          const i = remainders[k % remainders.length].i
          baseDef[i] += 1
          assigned += 1
          k += 1
        }
        distributedDefects = baseDef
      }

      allocations.forEach((a, i) => {
        const defects = distributedDefects[i] || 0
        const defect_rate = a.qty > 0 ? (defects / a.qty) * 100 : 0
        rows.push({ date, item: a.item, qty: a.qty, defects, defect_rate })
      })
    }

    return NextResponse.json(rows)
  } catch (err: any) {
    return NextResponse.json({ error: err?.message || 'Unknown error' }, { status: 500 })
  }
}