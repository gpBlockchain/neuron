import { BI, RPC } from '@ckb-lumos/lumos'

import { ChildProcess, StdioNull, StdioPipe, spawn, spawnSync } from 'child_process'
import { mkdirSync, cpSync, existsSync, appendFileSync, createWriteStream, readFileSync } from 'node:fs'
import type { WriteStream } from 'node:fs'
import { extractTarGz, platform, retry, rm } from '../utils/utils'
import path from 'path'

export const CKB_HOST = `127.0.0.1`
export const CKB_RPC_PORT = 8114

export const CKB_RPC_URL = `http://${CKB_HOST}:${CKB_RPC_PORT}`

let ckb: ChildProcess | null = null
let ckbMiner: ChildProcess | null = null
let ckbLog: WriteStream | null = null

const STOP_TIMEOUT_MS = 30_000
// ckb migrate --check returns 0 when a migrate is required, and 64 (ExitCode::Cli)
// when the data is already current. Same convention as CKB's check-migrate.sh.
const MIGRATE_CHECK_NOT_NEEDED = 64
const MIGRATE_TIMEOUT_MS = 300_000

const assertBinaryExists = (binary: string) => {
  if (!existsSync(binary)) {
    throw new Error(`CKB binary does not exist: ${binary}`)
  }
}

const openCkbLog = (): string => {
  mkdirSync('tmp', { recursive: true })
  return path.join('tmp', `ckb-${Date.now()}.log`)
}

const appendCkbLog = (logPath: string, text: string) => {
  appendFileSync(logPath, text.endsWith('\n') ? text : `${text}\n`)
}

const readCkbLogTail = (logPath: string | null, maxChars = 4000): string => {
  if (!logPath || !existsSync(logPath)) {
    return ''
  }
  const content = readFileSync(logPath, 'utf8')
  return content.length <= maxChars ? content : content.slice(content.length - maxChars)
}

const attachProcessLog = (process: ChildProcess, log: WriteStream) => {
  process.stdout?.on('data', (data: Buffer) => log.write(data))
  process.stderr?.on('data', (data: Buffer) => log.write(data))
}

const closeCkbLog = async () => {
  const log = ckbLog
  ckbLog = null
  if (!log) {
    return
  }
  await new Promise<void>(resolve => {
    log.end(() => resolve())
  })
}

const formatSpawnResult = (result: ReturnType<typeof spawnSync>): string => {
  const parts = [
    result.error ? String(result.error) : '',
    result.stdout ? String(result.stdout) : '',
    result.stderr ? String(result.stderr) : '',
    result.status != null ? `exit ${result.status}` : '',
    result.signal ? `signal ${result.signal}` : '',
  ].filter(Boolean)
  return parts.join('\n').trim()
}

const runCkbMigrate = (binary: string, decPath: string, args: string[], logPath: string) => {
  const command = [binary, ...args].join(' ')
  console.log(command)
  appendCkbLog(logPath, `$ ${command}\n`)
  const result = spawnSync(binary, args, {
    encoding: 'utf8',
    timeout: MIGRATE_TIMEOUT_MS,
  })
  const output = formatSpawnResult(result)
  if (output) {
    appendCkbLog(logPath, `${output}\n`)
    console.log(output)
  }
  return result
}

// Official CKB pattern: `if ckb migrate --check; then ckb migrate --force; fi`
const migrateCkbDataIfNeeded = (binary: string, decPath: string, logPath: string) => {
  console.log('check ckb migrate')
  const check = runCkbMigrate(binary, decPath, ['migrate', '--check', '-C', decPath], logPath)
  if (check.status === MIGRATE_CHECK_NOT_NEEDED) {
    console.log('CKB data does not need migrate')
    return
  }
  if (check.status !== 0 || check.error) {
    throw new Error(`ckb migrate --check failed: ${formatSpawnResult(check)}\nSee ${logPath}`)
  }
  console.log('CKB data needs migrate; running ckb migrate --force')
  const migrated = runCkbMigrate(binary, decPath, ['migrate', '--force', '-C', decPath], logPath)
  if (migrated.status !== 0 || migrated.error) {
    throw new Error(`ckb migrate --force failed: ${formatSpawnResult(migrated)}\nSee ${logPath}`)
  }
  console.log('CKB migrate done')
}

const stopProcess = (process: ChildProcess | null, name: string): Promise<void> => {
  if (!process || process.exitCode !== null || process.signalCode !== null) {
    return Promise.resolve()
  }

  return new Promise<void>(resolve => {
    let finished = false
    const finish = () => {
      if (finished) return
      finished = true
      clearTimeout(timer)
      resolve()
    }
    const timer = setTimeout(() => {
      console.warn(`${name}:\tSIGTERM timeout; sending SIGKILL`)
      try {
        process.kill('SIGKILL')
      } catch {}
      finish()
    }, STOP_TIMEOUT_MS)
    process.once('close', finish)
    process.once('exit', finish)
    process.once('error', finish)
    try {
      process.kill('SIGTERM')
    } catch {
      finish()
    }
  })
}

const ckbBinary = (binPath: string): string => {
  const binary = `${binPath}/ckb`
  switch (platform()) {
    case 'win':
      return binary + '.exe'
    case 'mac':
      //todo check intel
      return binary
    default:
      return binary
  }
}

export const startCkbNodeWithData = async (option: {
  binPath: string
  configPath: string
  dataPath: string
  decPath: string
  richIndexer: boolean
}) => {
  if (ckb !== null) {
    console.info(`CKB:\tckb is not closed, close it before start...`)
    await stopCkbNode()
  }
  await cleanCkbNode(option.decPath)
  console.log('start ckb node ')
  const binary = ckbBinary(option.binPath)
  assertBinaryExists(binary)
  mkdirSync(option.decPath, { recursive: true })
  cpSync(option.configPath, option.decPath, { recursive: true })
  await extractTarGz(option.dataPath, path.join(option.decPath, ...['data']))
  const logPath = openCkbLog()
  migrateCkbDataIfNeeded(binary, option.decPath, logPath)
  console.log('run start ckb cmd')
  const options = ['run', '-C', option.decPath]
  if (option.richIndexer) {
    options.push('--rich-indexer')
  } else {
    options.push('--indexer')
  }
  appendCkbLog(logPath, `$ ${binary} ${options.join(' ')}\n`)
  const stdio: (StdioNull | StdioPipe)[] = ['ignore', 'pipe', 'pipe']
  ckbLog = createWriteStream(logPath, { flags: 'a' })
  ckb = spawn(binary, options, { stdio })
  attachProcessLog(ckb, ckbLog)
  ckb.once('exit', (code, signal) => {
    const line = `ckb run exited code=${code} signal=${signal}\n`
    if (ckbLog) {
      ckbLog.write(line)
    } else {
      appendCkbLog(logPath, line)
    }
  })
  let ckbRpc = new RPC(CKB_RPC_URL)

  let tipBlock: string
  try {
    tipBlock = await retry(
      () =>
        ckbRpc.getTipBlockNumber().then(res => {
          if (Number(res) <= 0) return Promise.reject()
          return res
        }),
      {
        timeout: 60_000,
        delay: 250,
        retries: 240,
      }
    )
  } catch (error) {
    const tail = readCkbLogTail(logPath)
    const reason = error instanceof Error ? error.message || error.name : String(error)
    throw new Error(`CKB RPC tip was not ready within 60s (${reason}). Log: ${logPath}${tail ? `\n${tail}` : ''}`)
  }
  console.info('CKB started', BI.from(tipBlock).toNumber())
  try {
    await retry(
      () =>
        ckbRpc.getIndexerTip().then(res => {
          console.log('indexer tip block number:', BI.from(res.blockNumber).toNumber())
          if (Number(res.blockNumber) < BI.from(tipBlock).toNumber()) return Promise.reject()
          return res
        }),
      {
        timeout: 120_000,
        delay: 1000,
        retries: 120,
      }
    )
  } catch (error) {
    const tail = readCkbLogTail(logPath)
    const reason = error instanceof Error ? error.message || error.name : String(error)
    throw new Error(
      `CKB indexer tip did not catch up within 120s (${reason}). Log: ${logPath}${tail ? `\n${tail}` : ''}`
    )
  }
  console.info('CKB started', BI.from(tipBlock).toNumber())
}

export const startCkbMiner = (option: { decPath: string; binPath: string; limit?: number }) => {
  if (ckb == null) {
    console.error(`CKB:\tckb is not started, please start ckb before starting miner...`)
    return
  }
  if (ckbMiner !== null) {
    console.log('ckb miner already start ')
    return
  }
  const binary = ckbBinary(option.binPath)
  assertBinaryExists(binary)
  const options = ['miner', '-C', option.decPath]
  if (option.limit !== undefined) {
    options.push('--limit', option.limit.toString())
  }
  const stdio: (StdioNull | StdioPipe)[] = ['ignore', 'pipe', 'pipe']
  ckbMiner = spawn(binary, options, { stdio })
  if (ckbLog) {
    attachProcessLog(ckbMiner, ckbLog)
  }
  console.log('start miner  successful')
}

export const stopCkbNode = async () => {
  console.log('stop ckb node ')
  const miner = ckbMiner
  const node = ckb
  ckbMiner = null
  ckb = null
  await Promise.all([stopProcess(miner, 'CKB miner'), stopProcess(node, 'CKB node')])
  await closeCkbLog()
}

export const cleanCkbNode = async (decPath: string) => {
  console.log('clean ckb node env:', decPath)
  rm(decPath)
}
