import { useEffect } from 'react'
import { angleToMinutes } from '../../../domain/time/clock'
import { PAPER_HEX, rgbToHex, themeForBackground, toneAtMinutes } from './tone'

/**
 * 배경 톤: 첫 화면은 종이 톤, 시계 화면은 바늘 시각에 따른 하늘 톤.
 * 배경 밝기에 맞춰 글자 테마와 브라우저 theme-color도 바꾼다.
 */
export function useBackgroundTone(displayAngle: number, onboardingScreen: boolean): void {
  useEffect(() => {
    const root = document.documentElement
    const rgb = toneAtMinutes(angleToMinutes(displayAngle))
    const bg = onboardingScreen ? PAPER_HEX : rgbToHex(rgb)
    root.style.setProperty('--color-bg', bg)
    root.dataset.theme = onboardingScreen ? 'light' : themeForBackground(rgb)
    document.querySelector('meta[name="theme-color"]')?.setAttribute('content', bg)
  }, [displayAngle, onboardingScreen])
}
