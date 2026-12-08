#!/usr/bin/env node
/**
 * 应用架构图 DSL 生成器（分层视图）
 * 布局：左侧自上而下三层横带（接入 / 应用 / 数据）+ 右侧竖向支撑域泳道。
 * 用法：node app-arch.gen.cjs [out.json]
 */
const fs = require('fs');
const W = 1920, H = 1080, PAD = 32;
const LEFT_W = 1520;              // 左侧分层区宽度
const RIGHT_X = PAD + LEFT_W + 48;// 右侧支撑域起点
const RIGHT_W = W - RIGHT_X - PAD;
const LABEL_W = 120, CARD_H = 64, CARD_W = 230, GAP = 40;

const layered = [
  { id: 'access', y: 160, h: 116, label: '接入层', color: '#5B8FF9',
    cards: [['ui', '员工工作台'], ['thp', '第三方业务系统'], ['open', '开放平台 API']] },
  { id: 'app', y: 350, h: 170, label: '应用层', color: '#3AAE7B',
    cards: [['qa', '问答会话'], ['km', '知识管理'], ['ret', '检索编排'], ['cfg', '应用配置']] },
  { id: 'data', y: 640, h: 130, label: '数据层', color: '#7B61D9',
    cards: [['pg', 'PostgreSQL'], ['vec', '向量库'], ['redis', 'Redis'], ['oss', '对象存储']] },
];

const support = { id: 'support', label: '支撑域', color: '#C98A1B', y: 160, h: 470,
  cards: [['iam', '统一认证授权中心'], ['mq', '任务与消息'], ['audit', '审计']] };

const nodes = [], connectors = [];
const tint = (hex, k = 0.1) => {
  const n = parseInt(hex.slice(1), 16);
  const ch = (v) => 255 - Math.round((255 - v) * k);
  return '#' + [ch(n >> 16), ch((n >> 8) & 255), ch(n & 255)]
    .map((v) => v.toString(16).padStart(2, '0')).join('');
};

// ---- 左侧分层带 ----
layered.forEach((b) => {
  const inner = LEFT_W - LABEL_W - PAD * 2;
  const n = b.cards.length;
  const cw = Math.min(CARD_W + (n <= 3 ? 30 : 0), Math.floor((inner - GAP * (n - 1)) / n));
  const children = [{
    type: 'text', id: `${b.id}-label`, x: PAD, y: 0, width: LABEL_W - PAD, height: b.h,
    text: b.label, fontSize: 20, fontWeight: 'bold', textColor: b.color,
    textAlign: 'left', verticalAlign: 'middle',
  }];
  b.cards.forEach(([id, text], i) => {
    children.push({
      type: 'rect', id, x: LABEL_W + i * (cw + GAP), y: (b.h - CARD_H) / 2, width: cw, height: CARD_H,
      fillColor: '#FFFFFF', borderColor: b.color, borderWidth: 2, borderRadius: 10,
      text, fontSize: 16, textColor: '#1F2329', textAlign: 'center', verticalAlign: 'middle',
    });
  });
  nodes.push({
    type: 'frame', id: `${b.id}-band`, x: PAD, y: b.y, width: LEFT_W, height: b.h,
    layout: 'none', gap: 0, padding: 0,
    fillColor: tint(b.color), borderColor: tint(b.color, 0.25), borderWidth: 1, borderRadius: 14,
    children,
  });
});

// ---- 右侧支撑域（竖向泳道，虚线） ----
{
  const cw = RIGHT_W - 48;
  const children = [{
    type: 'text', id: 'support-label', x: 0, y: 0, width: RIGHT_W, height: 44,
    text: support.label, fontSize: 20, fontWeight: 'bold', textColor: support.color,
    textAlign: 'center', verticalAlign: 'middle',
  }];
  support.cards.forEach(([id, text], i) => {
    children.push({
      type: 'rect', id, x: 24, y: 84 + i * (CARD_H + 32), width: cw, height: CARD_H,
      fillColor: '#FFFFFF', borderColor: support.color, borderWidth: 2, borderRadius: 10,
      text, fontSize: 15, textColor: '#1F2329', textAlign: 'center', verticalAlign: 'middle',
    });
  });
  nodes.push({
    type: 'frame', id: 'support-band', x: RIGHT_X, y: support.y, width: RIGHT_W, height: support.h,
    layout: 'none', gap: 0, padding: 0,
    fillColor: tint(support.color), borderColor: support.color, borderWidth: 2, borderDash: 'dashed',
    borderRadius: 14, children,
  });
}

// ---- 连线 ----
const edge = (from, to, fa, ta, o = {}) => ({
  type: 'connector',
  connector: {
    from, to, fromAnchor: fa, toAnchor: ta, lineShape: 'rightAngle',
    lineColor: o.color || '#B0B7C3', lineWidth: 2,
    lineStyle: o.dashed ? 'dashed' : 'solid', endArrow: 'arrow',
    ...(o.label ? { label: o.label } : {}),
  },
});

// 接入 → 应用（目标顺序与来源顺序一致，避免交叉）
[['ui', 'qa'], ['thp', 'km'], ['open', 'ret']].forEach(([f, t]) => connectors.push(edge(f, t, 'bottom', 'top')));

// 应用 → 数据：一条汇总箭头，避免多对多蜘蛛网
connectors.push(edge('app-band', 'data-band', 'bottom', 'top', { label: '读写（统一数据访问）' }));

// 支撑域 → 应用：一条虚线，表达决策/能力依赖（不承载数据面）
connectors.push(edge('app-band', 'support-band', 'right', 'left', { color: support.color, dashed: true }));

const doc = {
  version: 2,
  nodes: [
    { type: 'text', id: 'title', x: PAD, y: 40, width: W - PAD * 2, height: 56, text: '应用架构图（分层视图）',
      fontSize: 30, fontWeight: 'bold', textColor: '#1F2329', textAlign: 'center', verticalAlign: 'middle' },
    { type: 'text', id: 'subtitle', x: PAD, y: 96, width: W - PAD * 2, height: 30,
      text: '横带 = 层，卡片 = 模块；实线 = 同步调用，虚线 = 决策 / 能力依赖', fontSize: 15,
      textColor: '#8A9099', textAlign: 'center', verticalAlign: 'middle' },
    ...nodes, ...connectors,
  ],
};
const out = process.argv[2] || 'app-arch.json';
fs.writeFileSync(out, JSON.stringify(doc, null, 2));
console.log(`written ${out}: ${doc.nodes.length} nodes`);
