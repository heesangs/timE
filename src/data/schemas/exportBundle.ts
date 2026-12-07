// 기록 내보내기 파일 형식 (로드맵 2-6, docs/DATABASE.md 9절).
// 다른 브라우저·기기로 옮길 때 쓴다. 내용은 저장 형식 v2(SelfLife)를 그대로 감싼다.
import * as v from 'valibot'
import type { SelfLife } from '../../domain/types'
import { validateBirthDate } from '../../domain/time/age'
import { selfLifeSchema } from './selfLife'

export const EXPORT_FORMAT = 'lifeclock-export' as const
export const EXPORT_VERSION = 1 as const
/** 이보다 긴 파일은 읽지 않는다 (1MB). 기록 수천 개도 수백 KB를 넘지 않는다. */
export const MAX_EXPORT_CHARS = 1_000_000

const exportBundleSchema = v.object({
  format: v.literal(EXPORT_FORMAT),
  version: v.literal(EXPORT_VERSION),
  exportedAt: v.string(),
  data: selfLifeSchema,
})

/** 내 인생 → 내보내기 파일 내용(JSON). */
export function toExportJson(data: SelfLife, now: Date): string {
  return JSON.stringify(
    { format: EXPORT_FORMAT, version: EXPORT_VERSION, exportedAt: now.toISOString(), data },
    null,
    2,
  )
}

/** 내보내기 파일 내용 → 내 인생. 형식이 다르거나, 생년월일이 유효하지 않거나, 너무 크면 null. */
export function parseExportJson(text: string, today: Date = new Date()): SelfLife | null {
  if (text.length > MAX_EXPORT_CHARS) return null
  let raw: unknown
  try {
    raw = JSON.parse(text)
  } catch {
    return null
  }
  const result = v.safeParse(exportBundleSchema, raw)
  if (!result.success) return null
  const data = result.output.data
  if (validateBirthDate(data.person.birthOn, today) !== null) return null
  return data
}
