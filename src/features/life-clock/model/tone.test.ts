import { describe, expect, it } from 'vitest'
import tokensCss from '../../../shared/styles/tokens.css?raw'
import indexHtml from '../../../../index.html?raw'
import { PAPER_HEX, TONE_KEYPOINTS, themeAtMinutes, toneHexAtMinutes } from './tone'

describe('색 원천 일치', () => {
  it('종이 톤은 tone.ts, tokens.css, index.html에서 같은 값이다', () => {
    const cssPaper = /--color-paper:\s*(#[0-9a-fA-F]{6})/.exec(tokensCss)?.[1]
    const metaTheme = /name="theme-color"\s+content="(#[0-9a-fA-F]{6})"/.exec(indexHtml)?.[1]
    expect(cssPaper?.toLowerCase()).toBe(PAPER_HEX.toLowerCase())
    expect(metaTheme?.toLowerCase()).toBe(PAPER_HEX.toLowerCase())
  })

  it('첫 페인트 배경(--color-bg)은 자정 톤과 같다', () => {
    const cssBg = /--color-bg:\s*(#[0-9a-fA-F]{6})/.exec(tokensCss)?.[1]
    expect(cssBg?.toLowerCase()).toBe(TONE_KEYPOINTS[0]!.hex.toLowerCase())
  })

  it('배경 톤 키 포인트를 tokens.css에 중복해 두지 않는다', () => {
    expect(tokensCss).not.toMatch(/--tone-/)
  })
})

describe('배경 톤', () => {
  it('키 포인트 값과 보간', () => {
    expect(toneHexAtMinutes(0)).toBe('#0b1020')
    expect(toneHexAtMinutes(360)).toBe('#b8c4d6')
    expect(toneHexAtMinutes(720)).toBe('#fff4d6')
    expect(toneHexAtMinutes(1080)).toBe('#e8a06b')
    expect(toneHexAtMinutes(1440)).toBe('#0b1020')
    // 03:00 은 깊은 밤과 새벽의 중간
    expect(toneHexAtMinutes(180)).toBe('#626a7b')
  })

  it('어두우면 dark 테마, 밝으면 light 테마', () => {
    expect(themeAtMinutes(0)).toBe('dark')
    expect(themeAtMinutes(120)).toBe('dark')
    expect(themeAtMinutes(360)).toBe('light')
    expect(themeAtMinutes(720)).toBe('light')
    expect(themeAtMinutes(1080)).toBe('light')
    expect(themeAtMinutes(1320)).toBe('dark')
    expect(themeAtMinutes(1440)).toBe('dark')
  })
})
