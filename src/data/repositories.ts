// 저장소 인터페이스 (ADR-004, ARCHITECTURE.md 3.5). 화면은 이것만 알고, 로컬인지 서버인지 모른다.
// 지금 화면이 쓰는 메서드만 둔다. 편집·삭제는 그 기능(로드맵 2-5)이 생길 때 추가한다.
import type { SelfLife } from '../domain/types'

/** 내 인생(Person + 기록). 비로그인은 로컬, 로그인하면 Supabase 구현을 쓴다 (Phase 3). */
export interface LifeRepository {
  /** 저장된 내 인생. 없거나 읽을 수 없으면 null (첫 화면으로). */
  loadSelf(): Promise<SelfLife | null>
  /** 생년월일로 새로 만들고 저장한다. 저장에 실패해도 만든 데이터를 돌려준다 (다음 저장 때 알린다). */
  createSelf(birthOn: string): Promise<SelfLife>
  /** 바뀐 내 인생 전체를 저장한다. 저장에 실패하면 reject (로드맵 2-7). */
  saveSelf(data: SelfLife): Promise<void>
  /** 모든 기록 지우기. */
  deleteAll(): Promise<void>
  /** 내보내기 파일 내용(JSON). 저장된 것이 아니라 넘겨받은 데이터(화면의 지금 상태)를 쓴다. */
  exportSelf(data: SelfLife): Promise<string>
  /** 내보내기 파일 내용을 읽는다. 읽을 수 없는 파일이면 null. 아무것도 바꾸지 않는다. */
  parseExport(text: string): Promise<SelfLife | null>
  /** 가져온 데이터로 바꾼다. 지금 데이터는 되돌리기용으로 보관한다. 실패하면 reject하고 아무것도 바꾸지 않는다. */
  replaceSelf(data: SelfLife): Promise<void>
}
