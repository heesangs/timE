// 비로그인 저장소: localStorage (storage.ts). 동기 함수를 Promise로 감싸기만 한다 (ARCHITECTURE.md 3.5).
import type { LifeRepository } from '../repositories'
import { clearAllLifeData, createSelfLife, loadSelfLife, saveSelfLife } from './storage'

export const localLifeRepository: LifeRepository = {
  loadSelf: async () => loadSelfLife(),
  createSelf: async (birthOn) => {
    const data = createSelfLife(birthOn)
    saveSelfLife(data)
    return data
  },
  saveSelf: async (data) => saveSelfLife(data),
  deleteAll: async () => clearAllLifeData(),
}
