# 体测查询（health-score）

## 目的

在功能页提供「体测查询」：通过学校体测子系统（tzcs.hut.edu.cn）查询历年体测成绩，展示最近一次总览、历年总分趋势与学年项目明细。行为与上游 `cc2562/superhut` 2026-11-04 最终版（`3d6372e` + 三个修复）对齐，实现按本仓库架构移植适配。

## 能力入口

- 功能页（FunctionPage）出现「体测查询」条目，走本仓库统一条目模型：`requiresJwxtToken: true`，点击先执行教务 token 续期，续期成功才进入体测页。
- 体测子系统（tzcs）的会话由 `HealthScoreApi` 独立建立，不依赖教务会话；教务 token 有效而智慧工大 token 失效时，页面进入认证失效态并返回上一页，不做页内原地重登。

## 站点与 CAS 链路

- 体测子系统基址 `https://tzcs.hut.edu.cn`；统一认证基址 `https://mycas.hut.edu.cn`。
- CAS 静默登录：`/cas/login?idToken=<智慧工大token>&service=<service>&token=<智慧工大token>`；`service` 指向 `tzcs.hut.edu.cn/sso/login.jsp?targetUrl=<tzcs/sso/index.jsp>`。
- 跳转链：CAS 校验 → `sso/login.jsp?targetUrl=…&ticket=…` → `sso/index.jsp`（空 body，靠 Cookie 建会话）→ `weixin/main.jsp`。targetUrl 直接写 main.jsp 会跳过建会话一步，导致 `/spQuery` 被 302 回登录流程。
- 重定向手动跟随，最多 6 跳，每跳收集 Set-Cookie；按 host 分桶（mycas 与 tzcs 会话互不干扰）。

## 会话建立（`_primeSession`）

- 进入时取持久化智慧工大 token；为空才调一次刷新，刷新失败不吞掉后续空 token 判定。
- token 为空 → 抛认证异常，文案「尚未登录智慧工大，请先登录后再查询体测」。
- 发一次服务列表请求（本仓库 `getFunctionList`）统一续期；认证类异常或门户接口失败都不阻断 CAS 链，由落点判定真实登录态。
- 请求前置 Cookie：`tzcs.hut.edu.cn` 分桶写入 `userToken=<token>`。
- CAS 落点解析 `main.jsp` 查询表单隐藏域（`stuNo`（base64 学号）、`schoolid`）；落点不在 tzcs 或页面像登录页 → 认证异常。
- 隐藏域缺失时回退本地学号（本仓库 `AppAuthStorage`），base64 编码后使用；本地学号为空 → 报「登录后返回的页面无法识别，请稍后重试」。
- 会话去重：并发请求共享同一次建会话 Future；`resetSession()` 清空全部会话状态。

## 查询请求

- 历年成绩：`POST /spQuery?method=scoreTotal`，表单编码 `stuNo=<base64>`、`schoolid=<schoolId>`；总览与趋势共用这份数据。
- 响应 302 时：location 不指向 `/spQuery` 则补会话后重试一次，否则/重试后仍失败按认证异常。
- 学年详情：`GET /spQuery?method=scoreDetails&schoolid=…&stuNo=…&year=…[&term=…]`；学年学期缺失的记录不允许发起详情请求（主页层提示「该学年缺少详情参数，无法查看」）。
- 详情响应 302 → 直接认证异常，不跟随（避免把登录页当成绩页）。
- 请求头：移动 UA（带 SuperApp 标记）、`Accept-Language: zh-CN`、`Referer`（落点或 main.jsp）；tzcs 域加 `Origin` 与 `X-Id-Token`（智慧工大 token），mycas 域加 `X-Requested-With: com.supwisdom.hut`；Sec-Fetch 系列按导航/接口区分。
- 超时：连接/发送 8s，接收 15s。Dio 网络错误转用户可读文案（超时/断网/服务异常各一则）。

## 页面识别与异常语义

- 登录页特征：含密码输入框、CAS/sso 登录链接或「请登录 / 登录已过期 / 未登录或登录已失效 / 用户未登录」。
- 「暂未开放查询 / 查询暂未开放 / 功能暂未开放」按认证失效处理，文案区分「体测查询暂未开放，或登录状态已失效，请稍后重试」「体测详情暂未开放，或登录状态已失效，请稍后重试」。
- `HealthScoreAuthException` → 页面展示「登录状态已失效」+「返回」按钮（返回上一页）；`HealthScoreException` 与未知错误 → 「体测数据加载失败」（或详情页「详情加载失败」）+「重试」。
- 解析失败（`HealthParseException`）包装为可重试的普通异常，文案带原因。

## 解析规则

- `parseMainForm`：读 main.jsp 隐藏域 `stuNo` / `schoolid`；找不到 `stuNo` 返回 null（触发本地学号回退）。
- `parseHealthStudentNo`：从页面标题「学号：xxxx」读明文学号，读不到返回空串；仅用于展示。
- `parseTermRecords`：支持「一张总表」与「每学年一张小表」两种页面，遍历所有带学年/得分表头的表并合并；行严格按服务端顺序；识别不到成绩表抛解析异常，页面明确「暂无」时返回空表。只做列名映射，不按项目名/等级文字提取数据。
- `parseDetailTable`：真实页面用 colspan 把表头分成「体测项目 / 成绩 / 得分 / 等级」四组，先按 colspan 展开表头再按组定位列；表头不可用或列数不匹配时按「首列项目名 + 列位置」兜底（positional），兜底列名「项目 / 成绩 / 得分 / 等级 / 列N」；单元格清洗零宽字符、`&nbsp;`、换行与多余空白。
- 记录排序：升序（趋势用）先比学年起始年再比学期；倒序（列表/总览用）反之。

## 主页行为

- 标题「体测查询」，顶栏刷新动作；加载中禁用刷新。
- 首次加载展示「正在查询体测成绩 / 正在连接学校体测平台，首次进入可能需要几秒」加载态。
- 成功：最近一次总览卡（大号总分「xx 分」、等级徽章、年级/加分/测试次数）→ 历年趋势卡（升序折线）→「历年记录」区块（次数计数）→ 历年记录列表（学年学期、年级/加分副标题、分数、等级徽章、箭头）。
- 下拉刷新与按钮刷新共用同一加载流程；刷新失败且有旧数据时保留旧数据、SnackBar 提示，不进入整页错误态（请求序号防竞态：晚到的旧响应不覆盖新状态）。
- 无记录空态：「暂无体测记录 / 学校体测平台还没有返回你的成绩，下拉或点击刷新再试一次」+ 刷新按钮，保留下拉刷新。
- 记录点击进入详情页；`hasDetail` 为假时 SnackBar「该学年缺少详情参数，无法查看」不跳转。

## 详情页行为

- 标题「体测详情」；进入即按所选学年学期加载。
- 加载态「正在加载体测详情」；认证失效/普通失败分别展示返回（上一页）与重试。
- 成功：汇总卡（学年学期 + 总分 + 等级）+「项目明细」表格卡（列头 + 服务端行序）；解析失败提示可重试文案。

## 展示规则

- 分数格式：整数不带小数点，非整数保留一位，缺失显示 `--`。
- 等级色调：分数优先（≥90 优 / ≥80 良 / ≥60 及格 / <60 不及格），分数缺失才按等级文字（优秀/良好/及格·合格/不及格）判断；仅用于配色，不参与数据提取。
- 卡片一律使用本仓库玻璃卡（对齐考试安排页同款）：内容卡 `GlassPanelStyle.list`（玻璃模糊 + `floatingSurfaceStrong`→体测绿淡渐变 + 体测绿细边框，24 圆角），总览大卡用 hero 风格；不用上游 `surfaceContainer` 灰色实底卡。暗色模式由组件自动加深。
- 体测主题色统一为体测绿 `0xFF0E8C86`：功能页入口图标色、卡片渐变与边框、趋势卡折线共用一个 accent；等级徽章保持彩色胶囊语义不变。
- 页面壳层使用本仓库现有 UI 体系对齐上游视觉语义（标题、刷新动作、区块标题、等级徽章）；状态视图（图标 + 标题 + 描述 + 进度/错误 + 操作按钮）在健康模块内自带实现，不引入上游共享组件。

## 本仓库适配映射（移植差异，行为不变）

- `CredentialStore.instance.readOrEmpty('user')` → `AppAuthStorage.readJwxtUsername()`（同读 `user` 键）。
- 上游单文件 `utils/hut_user_api.dart` → 本仓库 `lib/utils/hut_user_api/`（`getToken` / `refreshToken` / `getFunctionList` 与既有认证异常）。
- `theme/glass/GlassScaffold·GlassTopBar` → 本仓库 `core/ui/apple_glass.dart` 体系。
- `login/auth_status_view.dart` → 健康模块内自带状态视图组件。
- 上游 `HealthCard`（`Card.filled(surfaceContainer)` 灰色实底）→ 本仓库玻璃卡：`GlassPanelStyle.list` 玻璃模糊 + 体测绿淡渐变 + 细边框（总览大卡 hero 风格），对齐考试安排页卡片语言。
- `ionicons_plus` → `ionicons`；`fl_chart` 为本 change 新增依赖（趋势卡专用）。
- 不引入上游 `security/credential_store.dart`、`theme/glass/`、`login/auth_status_view.dart`、`widgets/material_grouped_list.dart`。

## Scenario: 正常查询

1. 用户在功能页点「体测查询」，教务 token 续期成功进入主页。
2. HealthScoreApi 建立 tzcs 会话（CAS 链 + Cookie 分桶），POST scoreTotal 得到历年记录。
3. 主页展示最近一次总览、趋势卡与倒序记录列表；点击任一学年进入详情页展示项目明细。

## Scenario: 登录态失效

1. 智慧工大 token 为空或 CAS 落点回登录页 / scoreTotal 返回 302 或登录页特征。
2. 主页展示「登录状态已失效」+「返回」；点返回回到功能页，不做页内重登。

## Scenario: 查询未开放或网络失败

1. scoreTotal 返回「暂未开放查询」或网络超时/断网。
2. 首次加载时展示对应错误态与「重试」；已有数据时仅 SnackBar 提示并保留旧数据。

## Scenario: 无记录

1. scoreTotal 解析成功但记录为空。
2. 主页展示「暂无体测记录」空态卡，下拉或按钮刷新可再试。
