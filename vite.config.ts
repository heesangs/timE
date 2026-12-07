/// <reference types="vitest/config" />
import react from '@vitejs/plugin-react'
import { defineConfig } from 'vite'

// https://vite.dev/config/
export default defineConfig({
  plugins: [react()],
  test: {
    include: ['src/**/*.test.ts', 'ingestion/**/*.test.ts', 'scripts/**/*.test.ts'],
    environment: 'node',
    // tone.test.ts가 tokens.css 원문(?raw)을 읽어 색 값이 맞는지 검사한다.
    css: { include: [/tokens\.css/] },
  },
})
