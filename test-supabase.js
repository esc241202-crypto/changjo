// changjo 테이블 테스트 스크립트
const { createClient } = require('@supabase/supabase-js');
const fs = require('fs');

// .env.local 파일에서 환경변수 직접 읽기
let supabaseUrl = '';
let supabaseAnonKey = '';

try {
  const envContent = fs.readFileSync('.env.local', 'utf8');
  const lines = envContent.split('\n');
  
  for (const line of lines) {
    if (line.startsWith('NEXT_PUBLIC_SUPABASE_URL=')) {
      supabaseUrl = line.split('=')[1].trim();
    }
    if (line.startsWith('NEXT_PUBLIC_SUPABASE_ANON_KEY=')) {
      supabaseAnonKey = line.split('=')[1].trim();
    }
  }
} catch (err) {
  console.error('Error reading .env.local:', err);
}

console.log('Supabase URL:', supabaseUrl);
console.log('Supabase Anon Key:', supabaseAnonKey ? 'Set' : 'Not set');

if (!supabaseUrl || !supabaseAnonKey) {
  console.error('Missing Supabase credentials');
  process.exit(1);
}

const supabase = createClient(supabaseUrl, supabaseAnonKey);

async function testSupabaseConnection() {
  console.log('\n=== Testing Supabase Connection ===');
  
  try {
    // 1. 모든 테이블 목록 조회 (PostgreSQL 시스템 테이블 사용)
    console.log('1. Fetching all tables...');
    const { data: tables, error: tablesError } = await supabase
      .rpc('get_tables');
    
    if (tablesError) {
      console.log('RPC function not available, trying alternative method...');
      
      // 대안: information_schema 사용
      const { data: schemaData, error: schemaError } = await supabase
        .from('information_schema.tables')
        .select('table_name')
        .eq('table_schema', 'public');
      
      if (schemaError) {
        console.log('Information schema not accessible, trying direct table access...');
        
        // 직접 테이블들을 시도해보기
        const tablesToTry = ['changjo', 'production_data', 'users', 'products'];
        
        for (const tableName of tablesToTry) {
          console.log(`\nTrying table: ${tableName}`);
          const { data, error } = await supabase
            .from(tableName)
            .select('*')
            .limit(1);
          
          if (error) {
            console.log(`  ❌ ${tableName}: ${error.message}`);
          } else {
            console.log(`  ✅ ${tableName}: Found (${data.length} records shown)`);
            if (data.length > 0) {
              console.log(`     Columns: ${Object.keys(data[0]).join(', ')}`);
              console.log(`     Sample data: ${JSON.stringify(data[0], null, 6)}`);
            }
          }
        }
      } else {
        console.log('Available tables:', schemaData.map(t => t.table_name));
      }
    } else {
      console.log('Available tables:', tables);
    }
    
    // 2. changjo 테이블 상세 확인
    console.log('\n=== Detailed changjo table check ===');
    const { data: changjoData, error: changjoError } = await supabase
      .from('changjo')
      .select('*')
      .limit(5);
    
    if (changjoError) {
      console.error('changjo table error:', changjoError);
      console.error('Error details:', JSON.stringify(changjoError, null, 2));
    } else {
      console.log('changjo table success!');
      console.log('Number of records:', changjoData.length);
      if (changjoData.length > 0) {
        console.log('Columns:', Object.keys(changjoData[0]));
        console.log('First record:', JSON.stringify(changjoData[0], null, 2));
      } else {
        console.log('Table exists but is empty');
      }
    }
    
    // 3. 테이블 스키마 정보 조회 시도
    console.log('\n=== Trying to get table schema ===');
    try {
      // PostgreSQL의 information_schema를 통해 컬럼 정보 조회
      const { data: columns, error: columnsError } = await supabase
        .rpc('get_table_columns', { table_name: 'changjo' });
      
      if (columnsError) {
        console.log('RPC for columns not available, trying SQL query...');
        
        // 직접 SQL 쿼리로 컬럼 정보 조회
        const { data: sqlResult, error: sqlError } = await supabase
          .from('information_schema.columns')
          .select('column_name, data_type, is_nullable')
          .eq('table_name', 'changjo')
          .eq('table_schema', 'public');
        
        if (sqlError) {
          console.log('SQL query failed, trying empty insert to discover columns...');
          
          // 빈 insert를 시도해서 에러 메시지로 컬럼 정보 파악
          const { error: insertError } = await supabase
            .from('changjo')
            .insert([{}]);
          
          if (insertError) {
            console.log('Insert error (this helps us see required columns):');
            console.log(insertError.message);
          }
        } else {
          console.log('Table columns:');
          sqlResult.forEach(col => {
            console.log(`  - ${col.column_name}: ${col.data_type} (nullable: ${col.is_nullable})`);
          });
        }
      } else {
        console.log('Table columns:', columns);
      }
    } catch (schemaErr) {
      console.log('Schema query failed:', schemaErr.message);
    }
    
  } catch (err) {
    console.error('Unexpected error:', err);
  }
}

testSupabaseConnection();