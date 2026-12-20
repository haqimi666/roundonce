export const cases = {
  sum: {
    name: "分批求和", plain: "先对各批求和", exact: "合并精确状态", cut: 2,
    title: "哪一步丢掉了 1？",
    note: "把切分线向左挪一格，观察两批小计合起来等于几。",
    initial: "9007199254740992\n1\n-9007199254740992",
    why: "在 2⁵³ 附近，往上相邻的两个双精度数相差 2。先加 1 会落在中点，按偶数规则舍回原值。保留下来的精确小计还含有这个 1。",
    method: "对照组在每一批里从左到右累加，再用双精度把两个小计相加。"
  },
  jitter: {
    name: "微秒抖动", plain: "在线样本方差", exact: "精确样本方差", cut: 3,
    title: "换个分批位置，会触发告警吗？",
    note: "观察样本方差是否超过 0.36 微秒²。试试把四条时间戳平均分成两批。",
    initial: "1700000000000000\n1700000000000000\n1700000000000001\n1700000000000001",
    why: "四个时刻只有 1 微秒的差别。精确均值在两者正中间，四个偏差的平方和是 1。除以 3 得到样本方差，低于告警阈值。",
    method: "对照组使用双精度 Welford 在线更新，合并两组的均值和离差平方和。两组都用 n − 1 作除数。"
  },
  dot: {
    name: "点积残差", plain: "先乘后加", exact: "保留完整乘积", cut: 1,
    title: "乘积里的小数去哪了？",
    note: "每行两个数相乘，再把所有乘积相加。看看先舍入乘积会漏掉多少。",
    initial: "1.0000000074505806  0.9999999925494194\n-1  1",
    why: "第一行是 (1 + h) × (1 − h)，其中 h = 2⁻²⁷。乘积 1 − 2⁻⁵⁴ 会舍入成 1。和第二行相加时，精确结果还剩 −2⁻⁵⁴。",
    method: "对照组把每个乘积先舍入为双精度，再分批累加。"
  },
  float: {
    name: "单精度输出", plain: "双精度转单精度", exact: "直接输出单精度", cut: 2,
    title: "多舍入一次，末位会变吗？",
    note: "比较两个单精度结果的末位。二进制图中，最右一格代表最低位。",
    initial: "1\n5.960464477539063e-8\n8.271806125530277e-25",
    why: "1 + 2⁻²⁴ 正好在两个单精度数之间。再加 2⁻⁸⁰，精确和更靠近右边的数。双精度小计却可能先回到中点。",
    method: "对照组先分批累加双精度数，最后转成单精度。两边都用就近舍入，中点取偶。"
  },
  fit: {
    name: "时钟校准", plain: "分别舍入系数", exact: "直接预测", cut: 2,
    title: "计数器在第 1 微秒读多少？",
    note: "每行是时刻和计数。用同一条拟合直线，比较两种计算预测值的方法。",
    initial: "1700000000000000  0\n1700000000000003  1\n1700000000000006  2\n1700000000000009  3",
    query: "1700000000000001",
    why: "计数器每 3 微秒增加 1，第一条读数后 1 微秒应为 1/3。把斜率、截距分别舍入，再用两个大数相减，会改变这个小量。",
    method: "两边共用基于精确统计量的最小二乘拟合。对照组先取双精度斜率和截距，再代入查询时刻。"
  }
};

const buffer = new DataView(new ArrayBuffer(8));

function word(token, label) {
  if (!/^[+-]?(?:[0-9]+(?:\.[0-9]*)?|\.[0-9]+)(?:e[+-]?[0-9]+)?$/i.test(token)) {
    throw new Error(label + "需要十进制数，支持科学计数法。");
  }
  const x = Number(token);
  if (!Number.isFinite(x)) throw new Error(label + "超出双精度范围。");
  if (x === 0 && /[1-9]/.test(token.split(/e/i)[0])) {
    throw new Error(label + "太小，转成双精度后会变成零。");
  }
  buffer.setFloat64(0, x);
  return buffer.getBigUint64(0).toString(16).padStart(16, "0");
}

export function read(kind, data, query) {
  if (!Object.hasOwn(cases, kind) || typeof data !== "string" || data.length > 4096) {
    throw new Error("请检查实验类型和数据长度。");
  }
  const columns = kind === "fit" || kind === "dot" ? 2 : 1;
  const rows = [];
  const labels = [];
  const lines = [];
  for (const [i, line] of data.split("\n").entries()) {
    const trimmed = line.trim();
    if (!trimmed) continue;
    const parts = trimmed.split(/\s+/);
    if (parts.length !== columns) throw new Error("第 " + (i + 1) + " 行应有 " + columns + " 个数。");
    rows.push(parts.map(item => word(item, "第 " + (i + 1) + " 行")));
    lines.push(i+1);
    labels.push(parts.join(columns === 1 ? "" : kind === "dot" ? " × " : " → "));
  }
  if (rows.length < 2 || rows.length > 12) throw new Error("请填写 2 到 12 行数据。");
  const input = { kind, rows, query: word(kind === "fit" ? query.trim() : "0", "查询时刻") };
  return { input, labels, lines };
}

export function calculate(engine, kind, data, query) {
  const {input, labels, lines} = read(kind, data, query);
  const trials = JSON.parse(engine(JSON.stringify(input)));
  if (typeof trials === "string") throw new Error(trials);
  if (trials.length !== labels.length + 1 || trials.some(t =>
      t.merged !== trials[0].merged || t.exact.bits !== trials[0].exact.bits)) {
    throw new Error("不同切分的状态不一致，请保留输入以便复查。");
  }
  return { labels, trials, lines };
}

export function alarm(value) {
  if (value.text === "+∞") return "告警";
  const x = Number(value.text);
  if (!Number.isFinite(x) || x < 0) return "无法判断";
  return x > 0.36 ? "告警" : "未告警";
}

export function openExperiment(engine, text) {
  let item;
  try {
    item = JSON.parse(text);
  } catch {
    throw new Error("请选择实验导出的 JSON 文件。");
  }
  if (!item || item.version !== 1 || typeof item.kind !== "string" ||
      !Object.hasOwn(cases,item.kind) || typeof item.query !== "string" ||
      item.query.length > 80 || /[\r\n]/.test(item.query) ||
      typeof item.data !== "string" || item.data.includes("\r") || !Number.isInteger(item.cut)) {
    throw new Error("无法识别实验记录。");
  }
  const { kind, data, query, cut } = item;
  const { trials } = calculate(engine,kind,data,query);
  if (cut < 0 || cut >= trials.length) throw new Error("切分位置超过了输入范围。");
  return { kind, data, query, cut };
}
