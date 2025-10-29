"use client"

import { useEffect, useState } from "react"
import { Card, CardContent, CardHeader, CardTitle } from "@/components/ui/card"
import { BarChart, Bar, XAxis, YAxis, CartesianGrid, ResponsiveContainer, ReferenceLine } from "recharts"

type ApiRow = { date: string; item: string; qty: number; defects: number }

export function StatusChart() {
  const [chartData, setChartData] = useState<Array<{ date: string; defectRate: number; fullDate: string }>>([])

  useEffect(() => {
    const fetchData = async () => {
      try {
        // 최근 7일 데이터만 가져오기 위한 시작 날짜 계산
        const today = new Date()
        const sevenDaysAgo = new Date(today)
        sevenDaysAgo.setDate(today.getDate() - 7)
        const startDate = sevenDaysAgo.toISOString().split('T')[0]
        
        const res = await fetch(`/api/production?vendor=DEFAULT&start=${startDate}`)
        if (!res.ok) throw new Error(`HTTP ${res.status}`)
        const rows: ApiRow[] = await res.json()
        
        const totals = new Map<string, { qty: number; defects: number }>()
        rows.forEach((r) => {
          const cur = totals.get(r.date) || { qty: 0, defects: 0 }
          cur.qty += r.qty || 0
          cur.defects += r.defects || 0
          totals.set(r.date, cur)
        })
        
        // 날짜별로 정렬하고 최근 7일만 선택
        const dates = Array.from(totals.keys()).sort()
        const recentDates = dates.slice(-7) // 최근 7일만
        
        const data = recentDates.map((iso) => {
          const mmdd = iso.slice(5, 7) + "-" + iso.slice(8, 10)
          const { qty, defects } = totals.get(iso) || { qty: 0, defects: 0 }
          const rate = qty > 0 ? Number(((defects / qty) * 100).toFixed(1)) : 0
          return { date: mmdd, defectRate: rate, fullDate: iso }
        })
        
        setChartData(data)
      } catch (e) {
        console.error("Failed to load status chart:", e)
        setChartData([])
      }
    }
    fetchData()
  }, [])



  return (
    <Card>
      <CardHeader>
        <CardTitle>불량률 현황 (최근 7일)</CardTitle>
      </CardHeader>
      <CardContent>
        <div className="h-80">
          <ResponsiveContainer width="100%" height="100%">
            <BarChart data={chartData} margin={{ top: 20, right: 30, left: 20, bottom: 5 }}>
              <CartesianGrid strokeDasharray="3 3" className="stroke-muted" />
              <XAxis dataKey="date" className="text-xs fill-muted-foreground" tick={{ fontSize: 12 }} />
              <YAxis className="text-xs fill-muted-foreground" tick={{ fontSize: 12 }} domain={[0, (dataMax) => Math.ceil((dataMax + 1) / 1) * 1]} />
              <Bar dataKey="defectRate" fill="#22c55e" radius={[4, 4, 0, 0]} />
            </BarChart>
          </ResponsiveContainer>
        </div>
      </CardContent>
    </Card>
  )
}
