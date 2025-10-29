"use client"

import { useState, useEffect } from "react"
import { Card, CardContent, CardHeader, CardTitle } from "@/components/ui/card"
import { BarChart, Bar, XAxis, YAxis, CartesianGrid, ResponsiveContainer, Legend } from "recharts"

type ApiRow = { date: string; item: string; qty: number; defects: number }

export function ImplementationChart() {
  const [displayData, setDisplayData] = useState<Array<{ date: string; production: number; fullDate: string }>>([])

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
        
        // aggregate daily totals
        const totalsMap = new Map<string, number>()
        rows.forEach((r) => {
          const d = r.date
          totalsMap.set(d, (totalsMap.get(d) || 0) + (r.qty || 0))
        })
        
        // 날짜별로 정렬하고 최근 7일만 선택
        const dates = Array.from(totalsMap.keys()).sort()
        const recentDates = dates.slice(-7) // 최근 7일만
        
        const bars = recentDates.map((iso) => {
          const mmdd = iso.slice(5, 7) + "-" + iso.slice(8, 10)
          const production = totalsMap.get(iso) || 0
          return { date: mmdd, production, fullDate: iso }
        })
        
        setDisplayData(bars)
      } catch (e) {
        console.error("Failed to load chart data:", e)
        setDisplayData([])
      }
    }
    fetchData()
  }, [])



  return (
    <Card>
      <CardHeader>
        <CardTitle>일별 생산량 현황 (최근 7일)</CardTitle>
      </CardHeader>
      <CardContent>
        <div className="h-80">
          <ResponsiveContainer width="100%" height="100%">
            <BarChart data={displayData} margin={{ top: 20, right: 30, left: 20, bottom: 5 }}>
              <CartesianGrid strokeDasharray="3 3" className="stroke-muted" />
              <XAxis dataKey="date" className="text-xs fill-muted-foreground" tick={{ fontSize: 12 }} />
              <YAxis className="text-xs fill-muted-foreground" tick={{ fontSize: 12 }} domain={[0, (dataMax) => Math.ceil((dataMax + 10) / 10) * 10]} />
              <Legend />
              <Bar dataKey="production" name="일별 생산량" fill="#22c55e" radius={[2, 2, 0, 0]} />
            </BarChart>
          </ResponsiveContainer>
        </div>
      </CardContent>
    </Card>
  )
}
