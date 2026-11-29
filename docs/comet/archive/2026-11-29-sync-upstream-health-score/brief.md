# 目标

把上游 `cc2562/superhut` 于 2026-11-04 新增并修复的「体测查询」功能移植进本项目（上游提交 `3d6372e` 新增功能入口，`184b156`、`3da1b6e`、`6bfee1c` 为当日修复；移植取修复后的最终状态）。功能完整对齐上游行为：功能页入口、体测主页（最近一次总览 + 历年趋势 + 历年记录）、学年详情页、以及上游移植测试的等价覆盖。移植方式为「移植适配」，不是直接 merge——入口文件与依赖基础设施两边架构已分叉，按本仓库现有模式（同 `sync-drink798-increment`）将上游实现映射到本仓库架构上。

# 范围

## 目录结构

### 新建 `lib/pages/health/`（自上游 `upstream/master` 移植并适配）

- `health_score_api.dart` — 体测子系统客户端：CAS 静默登录链路（`mycas.hut.edu.cn/cas/login` → `tzcs.hut.edu.cn/sso/login.jsp` → `sso/index.jsp` → `weixin/main.jsp`）、独立 Dio 与按 host 分桶 Cookie、`/spQuery?method=scoreTotal` 历年成绩查询、`/spQuery?method=scoreDetails` 学年详情查询、`HealthScoreAuthException` / `HealthScoreException` 两种异常语义。
- `health_score_models.dart` — `HealthTermRecord`（学年/学期/年级/加分/总分/等级）、`HealthScoreSnapshot`（升序/倒序视图、latest）、`HealthDetailTable`（列 + 行 + positional 兜底）、`formatHealthScore`（整数不带小数点、非整数保留一位）、`healthLevelTone`（分数优先、等级文字兜底）、`kHealthDefaultSchoolId`。
- `health_score_parser.dart` — `parseMainForm`（main.jsp 隐藏域 stuNo/schoolid）、`parseHealthStudentNo`（页面标题明文学号）、`parseTermRecords`（一张总表或每学年一张小表，合并、按服务端行序）、`parseDetailTable`（colspan 表头按组展开对齐，表头不可用时按位置解析）、`HealthParseException`。
- `health_score_page.dart` — 体测主页：加载/错误/空态与认证失效分支、最近一次总览卡、历年趋势卡、历年记录列表、下拉刷新、刷新失败保留旧数据。
- `health_score_detail_page.dart` — 学年详情页：总分汇总卡 + 项目明细表；加载/错误态与认证失效返回。
- `health_score_trend_chart.dart` — 历年总分趋势卡（fl_chart 折线）。
- `health_score_widgets.dart` — 等级徽章（色调）、卡片、区块标题等共享小组件。

### 修改 `lib/home/Functionpage/view.dart`

- 在 `_FunctionFeature` 列表新增「体测查询」条目（标题与图标沿用上游：体测查询 / fitness 类图标，`requiresJwxtToken: true`，复用本仓库统一的 `renewJwxtToken` / `openPage` 导航回调）。

### 新建 `test/`（自上游移植并适配）

- `test/health_score_parser_test.dart`、`test/health_score_api_test.dart`、`test/health_score_page_test.dart` — 适配 import 与凭据注入后保留上游用例语义。

### 修改 `pubspec.yaml`

- 新增 `fl_chart` 依赖（趋势图所需；上游同样为此新增该依赖）。

### 明确不建（非目标中详述）

不引入上游的 `lib/security/credential_store.dart`、`lib/theme/glass/`、`lib/login/auth_status_view.dart`、`lib/widgets/material_grouped_list.dart`；不改本仓库现有页面的行为。

# 非目标

- 不移植上游同一批次的「用电历史查询」等其他新功能（用户本次只要求体测）。
- 不移植上游的基础设施文件；健康模块需要的状态视图（图标 + 标题 + 描述 + 进度/错误 + 操作按钮）在本模块内自带实现，学号读取改用本仓库 `AppAuthStorage`，页面壳层用本仓库现有 UI 体系。
- 不做版本号变更、changelog 或发布流程（属发布任务）。
- 不改变体测功能的交互逻辑与页面结构：数据链路、解析规则、异常语义与上游保持一致。
- 不改动成绩/课表/空教室等现有教务链路（体测客户端为独立 Dio 与独立 Cookie 分桶，不接全局实例）。

# 约束与已确认决定

- 用户已确认（2026-11-29 对话）：把上游体测功能移植进来，采用移植而非直接合并。
- 用户已确认（2026-11-29 真机测试反馈）：体测页数据卡片弃用上游灰色实底卡，改用本仓库考试安排页同款玻璃卡（GlassPanel list 风格 + 体测绿淡渐变 + 细边框，总览卡 hero 风格）；体测主题色统一为体测绿 `0xFF0E8C86`（入口图标、卡片渐变、趋势折线共用），等级徽章保持彩色胶囊。
- 入口命名与上游一致：「体测查询」。
- 学号本地回退映射：上游 `CredentialStore.instance.readOrEmpty('user')` → 本仓库 `AppAuthStorage.readJwxtUsername()`（同读 `user` 键）。
- 智慧工大 token：沿用本仓库 `lib/utils/hut_user_api/` 的 `getToken` / `refreshToken` / `getFunctionList` 及其认证异常类型，替换上游单文件 `utils/hut_user_api.dart` 的同名用法。
- 图标包：上游 `ionicons_plus` → 本仓库 `ionicons`。
- 趋势图引入 `fl_chart` 新依赖，仅用于体测趋势卡。
- 真实站点联调（tzcs.hut.edu.cn 是否可用、CAS 是否放行）不在本 change 验收范围：静态验证以移植测试 + analyze 为准，真机验证由用户后续手工进行。

# 验收示例

- A1: 功能页出现「体测查询」入口，点击后先走本仓库统一教务 token 续期，再进入体测页；体测子系统会话由 HealthScoreApi 独立建立（来源：brief 目录结构/上游入口提交）。
- A2: 主页首次加载展示「正在查询体测成绩」加载态；成功后展示最近一次总览卡（大号总分 + 等级徽章 + 年级/加分/测试次数）、历年趋势卡、按学年学期倒序的历年记录列表（来源：上游 health_score_page）。
- A3: 下拉刷新与顶栏刷新可用；刷新失败保留旧数据并提示，不把整页打成错误态（来源：上游修复 `184b156` 语义 + page 实现）。
- A4: 无记录时展示「暂无体测记录」空态卡，保留下拉与按钮刷新两个入口（来源：上游 page `_EmptyCard`）。
- A5: 记录可点进入详情页；该学年缺少详情参数时提示「该学年缺少详情参数，无法查看」且不跳转；详情页展示总分汇总与项目明细表，表头按 colspan 组对齐、不可用时按位置兜底（来源：上游 detail/parser）。
- A6: 认证失效统一为「登录状态已失效」+「返回」按钮返回上一页，不做页内重新登录（上游 `3da1b6e`）；网络/服务失败为「体测数据加载失败」+「重试」；详情页认证失效同样返回上一页（来源：上游修复语义）。
- A7: API 行为对齐上游最终状态：CAS service 指向 sso/login.jsp（targetUrl 指向 sso/index.jsp）、tzcs Cookie 分桶、`userToken` Cookie + `X-Id-Token` 头、stuNo/schoolid 表单编码提交、详情 302 不跟随直接判认证失效、「暂未开放查询」按登录失效处理（来源：上游 api 最终版）。
- A8: 页面隐藏域缺失时回退本地学号（AppAuthStorage），学号为空时报「登录后返回的页面无法识别，请稍后重试」（来源：上游 `_primeSession` 兜底）。
- A9: 移植的 3 个测试文件适配后全部通过；`flutter analyze` 对本次改动文件/目录无新增问题（全量基线既有 info 不计入）。
- A10: 未引入上游基础设施文件，现有页面行为与依赖（除新增 fl_chart）不变。

# Open questions

（无 — 用户已在上轮确认「加，开始移植」；其余分歧均有可靠默认并已登记在约束中。）
