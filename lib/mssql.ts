import sql from 'mssql'

const config = {
  user: process.env.MSSQL_USER as string,
  password: process.env.MSSQL_PASSWORD as string,
  server: process.env.MSSQL_SERVER as string,
  database: process.env.MSSQL_DATABASE as string,
  port: process.env.MSSQL_PORT ? parseInt(process.env.MSSQL_PORT, 10) : 1433,
  options: {
    encrypt: (process.env.MSSQL_ENCRYPT || 'false').toLowerCase() === 'true',
    trustServerCertificate: (process.env.MSSQL_TRUST_CERT || 'true').toLowerCase() === 'true',
    enableArithAbort: true,
  },
} as sql.config

let poolPromise: Promise<sql.ConnectionPool> | null = null

export async function getMssqlPool(): Promise<sql.ConnectionPool> {
  if (!poolPromise) {
    poolPromise = new sql.ConnectionPool(config).connect()
  }
  return poolPromise
}

export { sql }