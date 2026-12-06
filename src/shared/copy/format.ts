// 도메인 계산 결과(숫자)를 화면 문구로 바꾸는 함수. 문구 자체는 copy.ts에 있다.
import { readout } from './copy'
import { ageToMinutes, minutesToTimeParts, type Delta } from '../../domain/time/clock'
import { displayAge, LIFE_SPAN_YEARS } from '../../domain/time/age'

/** "오전 8:09" */
export function formatTimeShort(minutes: number): string {
  const t = minutesToTimeParts(minutes)
  return readout.timeShort(t.isPm ? readout.pm : readout.am, t.hour12, t.mm)
}

/** "오전 8시 09분" */
export function formatTimeLong(minutes: number): string {
  const t = minutesToTimeParts(minutes)
  return readout.timeLong(t.isPm ? readout.pm : readout.am, t.hour12, t.mm)
}

/** "34세 · 오전 8:09" */
export function formatAgeTime(age: number, lifeSpan: number = LIFE_SPAN_YEARS): string {
  return readout.ageTime(displayAge(age, lifeSpan), formatTimeShort(ageToMinutes(age, lifeSpan)))
}

/** "34세 (오전 8시 09분)" */
export function formatAgeTimeLong(age: number, lifeSpan: number = LIFE_SPAN_YEARS): string {
  return readout.ageTimeLong(displayAge(age, lifeSpan), formatTimeLong(ageToMinutes(age, lifeSpan)))
}

/** aria-valuetext: "34세, 오전 8시 09분" */
export function formatAriaValueText(age: number, lifeSpan: number = LIFE_SPAN_YEARS): string {
  return readout.ariaValueText(displayAge(age, lifeSpan), formatTimeLong(ageToMinutes(age, lifeSpan)))
}

/** '' (현재) 또는 "현재보다 20년 전 (-4시간 48분)" */
export function formatDelta(delta: Delta): string {
  const hm = readout.hoursMinutes(delta.hours, delta.mins)
  if (delta.position === 'past') return readout.deltaPast(delta.years, hm)
  if (delta.position === 'future') return readout.deltaFuture(delta.years, hm)
  return ''
}
