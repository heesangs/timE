/** 글을 파일로 내려받는다 (Blob + a[download]). */
export function downloadText(fileName: string, text: string, type = 'application/json'): void {
  const url = URL.createObjectURL(new Blob([text], { type }))
  const a = document.createElement('a')
  a.href = url
  a.download = fileName
  document.body.appendChild(a)
  a.click()
  a.remove()
  // 클릭 직후 해제하면 일부 브라우저에서 내려받기가 취소되므로 조금 뒤에 해제한다.
  window.setTimeout(() => URL.revokeObjectURL(url), 1000)
}
