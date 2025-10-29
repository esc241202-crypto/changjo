"use client"
import { Button } from "@/components/ui/button"
import { Calendar, ChevronUp, ChevronDown } from "lucide-react"
import { useState, useEffect } from "react"
import { getProductionData, type ProductionData } from "@/lib/supabase"

interface DataTableProps {
  searchTerm: string
  pageSize: number
}

// 정렬 상태 타입 정의
type SortOrder = 'asc' | 'desc' | 'none'

function getWeekdayDatesKST(
  startYear: number,
  startMonth: number,
  startDay: number,
  endMonth: number,
  endDay: number,
) {
  const result: { dateStrKo: string; dateCode: string }[] = []
  const start = new Date(startYear, startMonth - 1, startDay)
  const end = new Date(startYear, endMonth - 1, endDay)

  for (let d = new Date(start); d <= end; d.setDate(d.getDate() + 1)) {
    const day = d.getDay()
    if (day === 0 || day === 6) continue // 주말 제외
    const m = d.getMonth() + 1
    const dd = d.getDate()
    const dateStrKo = `${m}월 ${dd}일`
    const dateCode = `25${String(m).padStart(2, "0")}${String(dd).padStart(2, "0")}`
    result.push({ dateStrKo, dateCode })
  }

  return result
}

export const beforeWeekdayDates = getWeekdayDatesKST(2025, 6, 23, 7, 4)
export const afterWeekdayDates = getWeekdayDatesKST(2025, 9, 22, 10, 2)



const productNames = [
  "SGP 각형각관 100 x 100 x 4.0T (KS D 3507)",
  "SGP 각형각관 75 x 75 x 3.2T (KS D 3507)",
  "SGP 각형각관 50 x 50 x 2.3T (KS D 3507)",
  "STK400 각형각관 80 x 80 x 3.2T (KS D 3556)",
  "STK400 각형각관 100 x 100 x 4.5T (KS D 3556)",
  "STK400 각형각관 60 x 60 x 2.3T (KS D 3556)",
]
type TableRow = {
  date: string
  item: string
  qty: number
  defects: number
}

function pickProducts(count: number) {
  const shuffled = [...productNames].sort(() => Math.random() - 0.5)
  return shuffled.slice(0, count)
}

const generateProductionData = () => {
  const rows: TableRow[] = []

  const RNG_SEED = 20251010
  function mulberry32(a: number) {
    return function () {
      let t = (a += 0x6d2b79f5)
      t = Math.imul(t ^ (t >>> 15), t | 1)
      t ^= t + Math.imul(t ^ (t >>> 7), t | 61)
      return ((t ^ (t >>> 14)) >>> 0) / 4294967296
    }
  }
  const rng = mulberry32(RNG_SEED)
  const rand = () => rng()
  const randomInt = (min: number, max: number) => Math.floor(rand() * (max - min + 1)) + min

  const distributeTotalAcrossItems = (total: number, items: string[]) => {
    const weights = items.map(() => rand() + 0.2)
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
    return items.map((item, i) => ({ item, qty: base[i] }))
  }

  // 도입 전: 각 평일 생산량은 110~130개 범위, 기간 평균 약 120개/일
  beforeWeekdayDates.forEach(({ dateStrKo }) => {
    const totalForDay = randomInt(110, 130)
    const items = productNames // 5개 품목에 분배
    const allocations = distributeTotalAcrossItems(totalForDay, items)
    allocations.forEach(({ item, qty }) => {
      if (qty > 0) rows.push({ date: dateStrKo, item, qty, defects: 0 })
    })
  })

  // 도입 후: 각 평일 생산량은 158개로 고정 (기간 평균 158개/일)
  // afterWeekdayDates.forEach(({ dateStrKo }) => {
  //   const totalForDay = 158
  //   const items = productNames
  //   const allocations = distributeTotalAcrossItems(totalForDay, items)
  //   allocations.forEach(({ item, quantity }) => {
  //     if (quantity > 0) rows.push({ date: dateStrKo, item, quantity, defects: 0 })
  //   })
  // })
  
  // 도입 후: 일별 생산량을 약간 변동시키되 기간 평균 158개/일을 정확히 맞춤
  const afterDaysCount = afterWeekdayDates.length
  const targetSum = 158 * afterDaysCount
  // 초기값을 150~166 범위에서 생성
  const afterTotals = Array.from({ length: afterDaysCount }, () => randomInt(150, 166))
  let currentSum = afterTotals.reduce((s, n) => s + n, 0)
  let diff = targetSum - currentSum
  // 합계를 정확히 맞추도록 1씩 증감하면서 조정
  let safety = 0
  while (diff !== 0 && safety < 5000) {
    const idx = Math.floor(rand() * afterDaysCount)
    const step = diff > 0 ? 1 : -1
    const candidate = afterTotals[idx] + step
    // 지나치게 큰/작은 값 방지 (약간 넓은 범위로 가드)
    if (candidate >= 145 && candidate <= 170) {
      afterTotals[idx] = candidate
      diff -= step
    }
    safety += 1
  }
  // 조정된 일별 총합을 각 품목에 분배하여 행 생성
  afterWeekdayDates.forEach(({ dateStrKo }, i) => {
    const totalForDay = afterTotals[i]
    const items = productNames
    const allocations = distributeTotalAcrossItems(totalForDay, items)
    allocations.forEach(({ item, qty }) => {
      if (qty > 0) rows.push({ date: dateStrKo, item, qty, defects: 0 })
    })
  })

  const beforeDatesSet = new Set(beforeWeekdayDates.map((d) => d.dateStrKo))
  const afterDatesSet = new Set(afterWeekdayDates.map((d) => d.dateStrKo))
  const beforeRows = rows.filter((r) => beforeDatesSet.has(r.date))
  const afterRows = rows.filter((r) => afterDatesSet.has(r.date))

  const allocateDefects = (subset: TableRow[], ratePercent: number) => {
    const totalQty = subset.reduce((sum, r) => sum + r.qty, 0)
    const targetDefects = Math.round(totalQty * (ratePercent / 100))
    if (targetDefects <= 0) return

    // 비례 배분 + 최대 잔여 방식
    const provisional = subset.map((r) => ({
      row: r,
      share: (r.qty / totalQty) * targetDefects,
    }))
    const base = provisional.map((p) => Math.floor(p.share))
    let assigned = base.reduce((s, v) => s + v, 0)
    const remainders = provisional.map((p, i) => ({ i, frac: p.share - base[i] }))
    remainders.sort((a, b) => b.frac - a.frac)

    // 1개씩 남은 결함 할당, 단 row.qty를 초과하지 않도록 제한
    let k = 0
    while (assigned < targetDefects && k < remainders.length * 5) {
      const i = remainders[k % remainders.length].i
      const cap = subset[i].qty
      if (base[i] < cap) {
        base[i] += 1
        assigned += 1
      }
      k += 1
    }

    // 실제 반영
    base.forEach((d, i) => {
      subset[i].defects = Math.min(d, subset[i].qty)
    })
  }

  // 도입후 기간: 날짜별로 약간 다른 불량률을 적용하되 전체 평균이 정확히 ratePercent가 되도록 분배
  const allocateDefectsByDay = (subset: TableRow[], ratePercent: number) => {
    const totalQty = subset.reduce((sum, r) => sum + r.qty, 0)
    const totalTargetDefects = Math.round(totalQty * (ratePercent / 100))
    if (totalTargetDefects <= 0) {
      subset.forEach((r) => (r.defects = 0))
      return
    }

    // 날짜별 그룹화
    const byDate: Record<string, { indices: number[]; qty: number }> = {}
    subset.forEach((r, idx) => {
      if (!byDate[r.date]) byDate[r.date] = { indices: [], qty: 0 }
      byDate[r.date].indices.push(idx)
      byDate[r.date].qty += r.qty
    })
    const dates = Object.keys(byDate)

    // 날짜별 기본 불량률을 생성 (±0.4% 범위에서 변동, 전체 평균은 나중에 정확히 보정)
    const dayEntries = dates.map((date) => {
      const dayQty = byDate[date].qty
      const delta = rand() * 0.8 - 0.4 // [-0.4, +0.4]
      const rate = Math.max(ratePercent - 0.5, Math.min(ratePercent + 0.5, ratePercent + delta))
      const rawDefects = (dayQty * rate) / 100
      return { date, dayQty, rawDefects }
    })

    // 정수 반올림 및 기간 총합 정확히 맞추기
    const baseDay = dayEntries.map((e) => Math.floor(e.rawDefects))
    let assignedDay = baseDay.reduce((s, v) => s + v, 0)
    const remainderDay = dayEntries.map((e, i) => ({ i, frac: e.rawDefects - baseDay[i] }))
    remainderDay.sort((a, b) => b.frac - a.frac)

    let t = 0
    while (assignedDay < totalTargetDefects && t < remainderDay.length * 5) {
      const i = remainderDay[t % remainderDay.length].i
      // 일일 불량수는 일일 생산량을 넘지 않도록 제한
      if (baseDay[i] < dayEntries[i].dayQty) {
        baseDay[i] += 1
        assignedDay += 1
      }
      t += 1
    }

    // 날짜별 목표 불량수를 품목 행에 비례 배분
    dates.forEach((date, di) => {
      const targetForDay = baseDay[di]
      const indices = byDate[date].indices
      const sumQty = indices.reduce((s, idx) => s + subset[idx].qty, 0)
      if (sumQty <= 0 || targetForDay <= 0) {
        indices.forEach((idx) => (subset[idx].defects = 0))
        return
      }

      const provisional = indices.map((idx) => ({ idx, share: (subset[idx].qty / sumQty) * targetForDay }))
      const base = provisional.map((p) => Math.floor(p.share))
      let assigned = base.reduce((s, v) => s + v, 0)
      const remainders = provisional.map((p, i) => ({ i, frac: p.share - base[i] }))
      remainders.sort((a, b) => b.frac - a.frac)

      let k = 0
      while (assigned < targetForDay && k < remainders.length * 5) {
        const i = remainders[k % remainders.length].i
        const rowIdx = provisional[i].idx
        const cap = subset[rowIdx].qty
        if (base[i] < cap) {
          base[i] += 1
          assigned += 1
        }
        k += 1
      }

      base.forEach((d, i) => {
        const rowIdx = provisional[i].idx
        subset[rowIdx].defects = Math.min(d, subset[rowIdx].qty)
      })
    })
  }

  // 기간 평균 불량률: 도입 전 6.0%, 도입 후 1.5%
  allocateDefects(beforeRows, 6.0)
  allocateDefectsByDay(afterRows, 1.5)

  return rows
}

export const productionDataRows = generateProductionData()

function formatDateKo(isoDate: string): string {
  const d = new Date(isoDate)
  if (isNaN(d.getTime())) return isoDate
  const m = d.getMonth() + 1
  const day = d.getDate()
  return `${m}월 ${day}일`
}

export default function DataTable({ searchTerm, pageSize }: DataTableProps) {
  const [productionData, setProductionData] = useState<TableRow[]>([])
  const [loading, setLoading] = useState(true)
  const [page, setPage] = useState(0)
  const [showWeekly, setShowWeekly] = useState(false)
  const [dateSortOrder, setDateSortOrder] = useState<SortOrder>('none') // 날짜 정렬 상태 추가

  // MSSQL 기반 API에서 전체 데이터 가져오기
  useEffect(() => {
    const fetchData = async () => {
      setLoading(true)
      try {
        // 2024년 9월 22일부터 전체 데이터 가져오기
        const res = await fetch(`/api/production?vendor=DEFAULT&start=2025-09-22`)
        if (!res.ok) throw new Error(`HTTP ${res.status}`)
        const rows: Array<{ date: string; item: string; qty: number; defects: number }> = await res.json()
        const convertedData = rows.map(r => ({
          date: formatDateKo(r.date),
          item: r.item,
          qty: r.qty,
          defects: r.defects,
        }))
        setProductionData(convertedData)
      } catch (error) {
        console.error('Failed to fetch production data:', error)
        // 에러 발생 시 빈 배열 사용
        setProductionData([])
      } finally {
        setLoading(false)
      }
    }

    fetchData()
  }, [])

  // 날짜 정렬 함수
  const handleDateSort = () => {
    const nextOrder: SortOrder = dateSortOrder === 'none' ? 'desc' : dateSortOrder === 'desc' ? 'asc' : 'none'
    setDateSortOrder(nextOrder)
  }

  // 날짜 파싱 함수 (한국어 날짜를 Date 객체로 변환)
  const parseKoDate = (dateStr: string): Date | null => {
    const match = dateStr.match(/(\d+)월 (\d+)일/)
    if (!match) return null
    const month = parseInt(match[1], 10)
    const day = parseInt(match[2], 10)
    // 2025년으로 가정
    return new Date(2025, month - 1, day)
  }

  // 정렬 아이콘 렌더링 함수
  const renderSortIcon = () => {
    if (dateSortOrder === 'asc') {
      return <ChevronUp className="h-4 w-4 ml-1" />
    } else if (dateSortOrder === 'desc') {
      return <ChevronDown className="h-4 w-4 ml-1" />
    }
    return null
  }

  // 데이터 필터링 및 정렬
  const filteredData = productionData
    .filter((item) => {
      if (!searchTerm) return true
      return (
        item.item.toLowerCase().includes(searchTerm.toLowerCase()) ||
        item.date.includes(searchTerm)
      )
    })
    .sort((a, b) => {
      if (dateSortOrder === 'none') return 0
      
      const dateA = parseKoDate(a.date)
      const dateB = parseKoDate(b.date)
      
      if (!dateA || !dateB) return 0
      
      if (dateSortOrder === 'asc') {
        return dateA.getTime() - dateB.getTime()
      } else {
        return dateB.getTime() - dateA.getTime()
      }
    })

  const calculateSummary = (data: typeof filteredData) => {
    const totalProduction = data.reduce((sum, item) => sum + item.qty, 0)
    const totalDefects = data.reduce((sum, item) => sum + item.defects, 0)
    const avgDefectRate = totalProduction > 0 ? (totalDefects / totalProduction) * 100 : 0

    return {
      totalProduction,
      totalDefects,
      avgDefectRate,
    }
  }

  const summary = calculateSummary(filteredData)

  // 주간 요약 계산을 위한 도우미 (parseKoDate는 위에서 이미 정의됨)
  const getWeekRange = (d: Date) => {
    const dow = d.getDay() // 0=Sun..6=Sat
    const offsetToMonday = (dow + 6) % 7
    const monday = new Date(d)
    monday.setDate(d.getDate() - offsetToMonday)
    const sunday = new Date(monday)
    sunday.setDate(monday.getDate() + 6)
    const label = `${monday.getMonth() + 1}월 ${monday.getDate()}일 ~ ${sunday.getMonth() + 1}월 ${sunday.getDate()}일`
    const key = `${monday.getFullYear()}-${monday.getMonth() + 1}-${monday.getDate()}`
    return { label, key }
  }
  const weeklyMap = new Map<string, { label: string; qty: number; defects: number }>()
  filteredData.forEach((item) => {
    const dt = parseKoDate(item.date)
    if (!dt) return
    const { label, key } = getWeekRange(dt)
    const cur = weeklyMap.get(key) || { label, qty: 0, defects: 0 }
    cur.qty += item.qty
    cur.defects += item.defects
    weeklyMap.set(key, cur)
  })
  const weeklySummaries = Array.from(weeklyMap.values()).sort((a, b) => a.label.localeCompare(b.label, "ko-KR"))

  // Pagination
  const start = page * pageSize
  const end = Math.min(start + pageSize, filteredData.length)
  const pageItems = filteredData.slice(start, end)
  const canPrev = page > 0
  const canNext = end < filteredData.length

  // 로딩 상태 표시
  if (loading) {
    return (
      <div className="space-y-4">
        <div className="flex items-center justify-center py-8">
          <div className="text-sm text-muted-foreground">데이터를 불러오는 중...</div>
        </div>
      </div>
    )
  }

  return (
    <div className="space-y-4">
      <div className="flex items-center gap-2">
        <Calendar className="h-4 w-4 text-muted-foreground" />
        <span className="text-sm font-medium">전체 생산실적 데이터</span>
        <Button variant="secondary" size="sm" onClick={() => setShowWeekly((v) => !v)}>
          {showWeekly ? "일별현황" : "주간현황"}
        </Button>
      </div>

      {showWeekly && (
        <div className="rounded-md border">
          <div className="overflow-x-auto">
            <table className="w-full">
              <thead>
                <tr className="border-b bg-muted/50">
                  <th className="px-4 py-3 text-left text-sm font-medium text-muted-foreground">주간</th>
                  <th className="px-4 py-3 text-left text-sm font-medium text-muted-foreground">생산량</th>
                  <th className="px-4 py-3 text-left text-sm font-medium text-muted-foreground">불량수</th>
                  <th className="px-4 py-3 text-left text-sm font-medium text-muted-foreground">불량률</th>
                </tr>
              </thead>
              <tbody>
                {weeklySummaries.map((w, idx) => (
                  <tr key={idx} className="border-b hover:bg-muted/50 transition-colors">
                    <td className="px-4 py-3 text-sm font-medium text-primary">{w.label}</td>
                    <td className="px-4 py-3 text-sm">{w.qty}</td>
                    <td className="px-4 py-3 text-sm">{w.defects}</td>
                    <td className="px-4 py-3 text-sm">{(w.qty > 0 ? (w.defects / w.qty) * 100 : 0).toFixed(1)}%</td>
                  </tr>
                ))}
                <tr className="border-b-2 bg-primary/5 font-medium">
                  <td className="px-4 py-3 text-sm font-bold">합계</td>
                  <td className="px-4 py-3 text-sm font-bold">{weeklySummaries.reduce((s, w) => s + w.qty, 0)}개</td>
                  <td className="px-4 py-3 text-sm font-bold">{weeklySummaries.reduce((s, w) => s + w.defects, 0)}개</td>
                  <td className="px-4 py-3 text-sm font-bold">
                    {(() => {
                      const qty = weeklySummaries.reduce((s, w) => s + w.qty, 0)
                      const defects = weeklySummaries.reduce((s, w) => s + w.defects, 0)
                      return (qty > 0 ? (defects / qty) * 100 : 0).toFixed(1)
                    })()}%
                  </td>
                </tr>
              </tbody>
            </table>
          </div>
        </div>
      )}

      <div className={`rounded-md border ${showWeekly ? "hidden" : ""}`}>
        <div className="overflow-x-auto">
          <table className="w-full">
            <thead>
              <tr className="border-b bg-muted/50">
                <th 
                  className="px-4 py-3 text-left text-sm font-medium text-muted-foreground cursor-pointer hover:bg-muted/70 transition-colors flex items-center"
                  onClick={handleDateSort}
                >
                  날짜
                  {renderSortIcon()}
                </th>
                <th className="px-4 py-3 text-left text-sm font-medium text-muted-foreground">품목</th>
                <th className="px-4 py-3 text-left text-sm font-medium text-muted-foreground">생산량</th>
                <th className="px-4 py-3 text-left text-sm font-medium text-muted-foreground">불량수</th>
                <th className="px-4 py-3 text-left text-sm font-medium text-muted-foreground">불량률</th>
              </tr>
            </thead>
            <tbody>
              {pageItems.map((item, idx) => (
                <tr key={idx} className="border-b hover:bg-muted/50 transition-colors">
                  <td className="px-4 py-3 text-sm font-medium text-primary">{item.date}</td>
                  <td className="px-4 py-3 text-sm">{item.item}</td>
                  <td className="px-4 py-3 text-sm">{item.qty}개</td>
                  <td className="px-4 py-3 text-sm">{item.defects}개</td>
                  <td className="px-4 py-3 text-sm">{(item.qty > 0 ? (item.defects / item.qty) * 100 : 0).toFixed(1)}%</td>
                </tr>
              ))}
              {pageItems.length === 0 && (
                <tr>
                  <td colSpan={5} className="px-4 py-8 text-center text-sm text-muted-foreground">
                    검색 결과가 없습니다.
                  </td>
                </tr>
              )}
            </tbody>
            <tfoot>
              <tr className="border-t-2 bg-muted/20 font-medium">
                <td className="px-4 py-3 text-sm font-bold text-foreground">통계</td>
                <td className="px-4 py-3 text-sm text-muted-foreground">총 {filteredData.length}개 항목</td>
                <td className="px-4 py-3 text-sm font-bold text-primary">{filteredData.reduce((sum, item) => sum + item.qty, 0).toLocaleString()}개</td>
                <td className="px-4 py-3 text-sm font-bold text-destructive">{filteredData.reduce((sum, item) => sum + item.defects, 0).toLocaleString()}개</td>
                <td className="px-4 py-3 text-sm font-bold text-orange-600">
                  {filteredData.length > 0 
                    ? ((filteredData.reduce((sum, item) => sum + item.defects, 0) / 
                        filteredData.reduce((sum, item) => sum + item.qty, 0)) * 100).toFixed(2)
                    : 0}%
                </td>
              </tr>
            </tfoot>
          </table>
        </div>
      </div>

      <div className="flex items-center justify-between text-sm text-muted-foreground">
        <div>
          총 {filteredData.length}개 항목 중 {filteredData.length === 0 ? 0 : start + 1}-{end}개 표시
        </div>
        <div className="flex items-center gap-2">
          <Button variant="outline" size="sm" onClick={() => setPage((p) => Math.max(0, p - 1))} disabled={!canPrev}>
            이전
          </Button>
          <Button variant="outline" size="sm" onClick={() => setPage((p) => (canNext ? p + 1 : p))} disabled={!canNext}>
            다음
          </Button>
        </div>
      </div>
    </div>
  )
}
