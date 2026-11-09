// 一条备注算「详细说明」（收进详情抽屉，不留在卡片上）：去掉首尾空白后非空，且长度超过 200 字符、或有行首为表格 / 列表 / 标题 / 代码围栏。
const DOC_LINE = /^\s*(?:\||[-*+]\s|\d+\.\s|#{1,6}\s|```)/m;
export const isDocNote = (note) => {
  const s = String(note ?? "").trim();
  return !!s && (s.length > 200 || DOC_LINE.test(s));
};
