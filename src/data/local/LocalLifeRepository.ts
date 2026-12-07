// 비로그인 저장소: localStorage (storage.ts). 동기 함수를 Promise로 감싸기만 한다 (ARCHITECTURE.md 3.5).
import type { LifeRepository } from '../repositories'
import { parseExportJson, toExportJson } from '../schemas/exportBundle'
import { clearAllLifeData, createSelfLife, loadSelfLife, replaceSelfLife, saveSelfLife } from './storage'

export class SaveFailedError extends Error {
  constructor() {
    super('save failed')
    this.name = 'SaveFailedError'
  }
}

export const localLifeRepository: LifeRepository = {
  loadSelf: async () => loadSelfLife(),
  createSelf: async (birthOn) => {
    const data = createSelfLife(birthOn)
    saveSelfLife(data)
    return data
  },
  saveSelf: async (data) => {
    if (!saveSelfLife(data)) throw new SaveFailedError()
  },
  deleteAll: async () => clearAllLifeData(),
  exportSelf: async (data) => toExportJson(data, new Date()),
  parseExport: async (text) => parseExportJson(text),
  replaceSelf: async (data) => {
    if (!replaceSelfLife(data)) throw new SaveFailedError()
  },
}
