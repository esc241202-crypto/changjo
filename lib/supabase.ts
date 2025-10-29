import { createClient } from '@supabase/supabase-js'

const supabaseUrl = process.env.NEXT_PUBLIC_SUPABASE_URL
const supabaseAnonKey = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY

// 환경 변수가 설정되지 않은 경우 null로 설정
export const supabase = supabaseUrl && supabaseAnonKey 
  ? createClient(supabaseUrl, supabaseAnonKey)
  : null

// 생산 데이터 타입 정의 (changjo 테이블 컬럼에 맞춤)
export interface ProductionData {
  id?: number
  date: string
  item: string
  qty: number
  defects: number
  defects_rate?: number
  created_at?: string
}

// changjo 테이블에서 모든 데이터 가져오기
export async function getProductionData(): Promise<ProductionData[]> {
  if (!supabase) {
    console.log('Supabase not configured, returning empty array')
    return []
  }

  const { data, error } = await supabase
    .from('changjo')
    .select('*')
    .order('date', { ascending: true })

  if (error) {
    console.error('Error fetching data from changjo table:', error)
    return []
  }

  return data || []
}

// changjo 테이블에서 특정 날짜 범위의 데이터를 가져오는 함수
export async function getProductionDataByDateRange(startDate: string, endDate: string): Promise<ProductionData[]> {
  if (!supabase) {
    console.log('Supabase not configured, returning empty array')
    return []
  }

  const { data, error } = await supabase
    .from('changjo')
    .select('*')
    .gte('date', startDate)
    .lte('date', endDate)
    .order('date', { ascending: true })

  if (error) {
    console.error('Error fetching data from changjo table by date range:', error)
    return []
  }

  return data || []
}

// changjo 테이블에 데이터를 삽입하는 함수
export async function insertProductionData(data: Omit<ProductionData, 'id' | 'created_at' | 'defects_rate'>) {
  if (!supabase) {
    console.log('Supabase not configured, cannot insert data')
    return null
  }

  const { data: result, error } = await supabase
    .from('changjo')
    .insert([data])
    .select()

  if (error) {
    console.error('Error inserting data to changjo table:', error)
    return null
  }

  return result
}