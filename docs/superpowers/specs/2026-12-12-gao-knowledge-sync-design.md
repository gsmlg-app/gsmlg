# GaoKnowledge 离线同步 v1 接入设计与实现

2026-12-14 修订 · GSMLG Service · 已在 macOS 本机验证

本文更新 2026-12-12 的协议提案。GSMLG 维护一份可离线读写的完整副本，使用 S3 传输原始文件，使用 Sync API 协调增删改。冲突保留双方供用户选择。第 9 节区分了本机真实服务联调、原生界面测试和仍需部署环境验证的项目。

**协议依据**为 [gsmlg_umbrella@5e04dbd 的离线同步 v1](https://github.com/gsmlg-dev/gsmlg_umbrella/blob/5e04dbdbc319dc0f3533f741835dab3825408f27/docs/gao_knowledge/sync.md)。[上游 #17](https://github.com/gsmlg-dev/gsmlg_umbrella/issues/17) 请求的六个动作已在该提交提供。本地隔离环境已验证 v1。目标生产环境是否已部署、完成迁移和首次扫描，以及设备能否访问 Admin 和 ESS，仍需实测。

## 1. 用户如何使用

在 **Service → GaoKnowledge** 添加连接，填写 Admin 地址、Bundle ID、S3 端点并配置两套凭据。一个连接对应一个授权 Bundle，可在同一设备配置多个 Bundle。v1 没有发现 Bundle 或签发凭据的客户端接口。连接页分开显示 Admin 授权、清单就绪和 S3 传输结果。空库只能先确认清单，首次真实传输再验证相应的 S3 权限。

进入 Bundle 后默认浏览本地目录。首轮显示清单页数、已校验文件数和字节数，清单收齐后再给总量。支持暂停、继续、立即同步、查看待上传和逐项解决冲突。下载期间可读已就绪文件，未到达的文件显示「待下载」。首轮完整清单到达前不允许编辑未知路径。已有副本重新对账时仍可离线工作。

- 全量覆盖所有可见 OKF 文件，包括 `index.md`、`log.md`、图片、PDF、零字节文件和未引用的二进制资源。保留原始字节、frontmatter、大小写及 Unicode。删除文档不级联删除目录或共享资源。
- 编辑器和端侧处理程序都通过 `KnowledgeRepository` 读写。可新建、修改、导入替换、删除和另存为。文本编辑使用 `app_lib/editor` 的 `EditorText` 和 `DmCodeEditor`，未编辑的文件不重新编码。超出编辑器能力的文件仍可完整同步、读取和替换。
- 首版面向有持久文件系统的原生客户端。手动同步、App 前台启动或恢复、联网恢复及本地保存后触发同步，同一副本合并重复触发。前台每轮成功后等待 30 秒再拉取，网络失败后按 2–128 秒退避并监听联网恢复，手动暂停优先。不依赖常驻后台任务。首版不监听外部目录，不做 Embedding、Agent Memory 导入或 AI 加工。

| 界面状态 | 可验证条件 |
| --- | --- |
| 全量下载完成 | 同一范围内已收齐清单并完成一次追赶，目标检查点所有可见文件均有通过长度和 SHA-256 校验的本地内容。冲突的远端版本也计入，待下载、损坏或仅有元数据均不计入。 |
| 待上传 / 待确认 / 有冲突 | 分别显示本地修改、结果未知的提交和未解决路径数。这些状态可与完整离线副本同时存在。 |
| 截至上次拉取已同步 | 完整副本已就绪，最后一次 `changes` 返回 `complete=true`，对应工作全部落地，无待提交、未知结果、冲突或失败。记录本地完成时间，离线时保留该时间及离线标记。 |

Admin、MCP 和直接 S3 修改依赖上游扫描，默认每 30 秒启动一轮，另有遍历、缺失确认和积压延迟。同一路径的中间写入可能合并。界面只承诺同步到已观测的检查点，不能承诺当前 ESS 的实时状态或完整历史。

## 2. 连接、身份和授权

| 环境 | Web 入口 | Admin 候选地址 |
| --- | --- | --- |
| 内网 | https://gsmlg.net | https://admin.gsmlg.net |
| 外网 | https://gsmlg.org | https://admin.gsmlg.org |

每个部署配置受信任的 Admin 与 S3 地址对。优先内网，仅在网络不可达时尝试预先配置的同部署外网入口。不能从 Web/Admin 域名推导 S3 地址，也不能根据响应中的 bucket 切换主机。使用 HTTPS，仅回环地址允许 HTTP，外网 Admin 按部署要求配置 mTLS 客户端证书。证书校验、授权失败或跨主机重定向时停止。切换入口先以原游标或原 scope 验证身份，禁止把凭据跟随重定向发送。

- **Admin** 使用专用、限期、带 `gao_knowledge_bundles` 授权的 `gao_knowledge_sync` Bearer。到期后由运维为原账号重新签发。普通登录、刷新令牌和 Backplane token 均不适用。
- **ESS** 使用独立的账号级 S3 Access Key 和 Secret Key。采用 path-style、AWS SigV4、服务 `s3`、区域 `us-east-1`。仅授权可见前缀的 `GetObject`、`GetObjectVersion` 和该账号隐藏暂存前缀的 `PutObject`。空前缀须隔离隐藏区读取。无需 `ListBucket`，不授予正式路径写入、删除或客户端清理暂存区的权限。
- **App** 通过 `VaultRepository` 以 `gao_knowledge_<replicaId>` 为键将 Bearer、S3 凭据及可选的 PEM 证书和私钥一次写入系统安全存储，避免换证时混用不同批次的凭据。仅 Admin 的 `SecurityContext` 加载这对 PEM。Drift 只保留连接参数及副本 ID。两个网络客户端分别设置认证，不挂载会采集正文的 `ApiCaptureInterceptor` 或 `LoggingHttpClient`。网络层将错误归类后再交给 UI，避免直接展示原始请求、响应或异常中的敏感内容。
- **副本隔离** 使用本地部署配置、账号绑定、Bundle ID 和服务端 `scope` 确定副本。将 `scope`、`cursor`、`revision` 当作不透明值，仅做相等判断和原样回传。换账号、存储代次改变或签名密钥轮换后，若 scope 不同，暂停旧副本及队列，用户为新范围单独添加连接。原账号重新授权且验证属于原范围后才可恢复旧队列。断开连接会清除该连接的凭据，保留本地文件、冲突和待提交队列。

## 3. App 模块与持久化

本文位于 `gsmlg-app/gsmlg` 的 `docs/superpowers/specs/2026-12-12-gao-knowledge-sync-design.md`。实现基于 `main@3f5c3f43`，下表给出可直接审阅的工作区路径。

| 位置 | 职责 |
| --- | --- |
| `lib/screens/service/service_screen.dart`、`service_routes.dart`、`gao_knowledge/` | 增加 `AppGridTile` 和 `/service/gao-knowledge` 下的连接、目录、编辑、进度与冲突页。路由使用本地 ID，文案进入 `app_lib/locale`。 |
| `app_bloc/knowledge/` | `KnowledgeBloc` 处理连接、浏览、保存、同步、暂停和冲突选择。订阅仓库状态，页面关闭不丢失任务。 |
| `app_lib/knowledge/` | `KnowledgeRepository` 统一提供目录、按路径读取、带本地序号的保存和删除。每副本一个同步任务，串行协调远端状态，同路径串行发布，独立文件限制并发传输。 |
| `app_api/gao_knowledge/` | `KnowledgeHttpTransport` 实现 `KnowledgeTransport`，分别用两个 `HttpClient` 发送六个 JSON 动作、指定版本 GET 和暂存 PUT。复用现有 `aws_signature_v4` 依赖，Route53 的 XML 请求拦截器不适用于原始字节流。 |
| `app_lib/database/` | `AppDatabase` 从 schema 28 升至 29，新增五张 Drift 表，与 `AgentKnowledgeTable` 分离。 |
| `app_lib/provider/lib/src/main.dart` | `MainProvider` 从已有数据库和 Vault 构造仓库，再注入 BLoC，负责释放同步任务。新包按 Dart workspace 约定注册。 |

**文件存储**采用不可变内容。应用在 Application Support 的 `gao_knowledge/<replicaId>/` 下保存不可变文件和同卷临时文件。Drift 使用精确相对路径作为逻辑目录，指向副本内按 SHA-256 存放的内容。这样同一份已校验内容可以同时供共同基线、编辑和上传使用，设备文件系统的大小写或 Unicode 折叠也不会让两个路径覆盖同一文件。导出时单独选定目标文件，不将远端逻辑路径拼入本机文件系统。

| Drift 记录及唯一键 | 持久内容 |
| --- | --- |
| `KnowledgeReplicas(id)` | Bundle、入口、scope、活动 cursor、临时 baselineCursor、页数、重建、连接与暂停状态、最后同步时间。 |
| `KnowledgeInventory(replica, path)` | 每副本同时仅有一份未完成的清单，逐项存原始观测，只有收齐后才替换活动目标。 |
| `KnowledgeFiles(replica, path)` | 共同版本、本地与远端摘要和大小、本地序号 seq、显式修改或删除、待下载、冲突、远端未知、拒绝原因和重命名依赖。双方内容在冲突期间均被引用。 |
| `KnowledgeIntents(replica, path)` | 唯一 request_id、捕获的 seq、不可变 stage/commit JSON、是否已进入发送阶段。每路径最多一条未决请求。 |
| `KnowledgeObservations(replica, operationId)` | 分别保存已消费变更的标志 consumed 与成功回执 receipt。即使已收到回执，也按顺序消费本机回显，避免同一页中较早的写入覆盖本机提交结果。 |

本地保存先对字节快照计算摘要，将新内容写入临时文件并刷新到磁盘，同卷原子移入内容目录。再用一个 Drift 事务检查读取时的 localSeq，更新文件引用、递增序号并登记待提交意图，提交成功才向编辑器报告已保存。删除只登记显式意图并保留可恢复内容。远端安装在事务中复核目标版本并重新读取本地编辑状态，任何会改变编辑器读到内容的发布都递增序号。旧编辑会话保存失败时保留草稿供比较。

进程在文件发布后、事务前终止只会留下未引用文件。重启先恢复队列和下载任务，无错误的一轮结束后，每个副本在进程内每天至多清理一次。只检查超过一天的自有临时文件及哈希文件，保留基线、当前视图、冲突和在途提交引用的全部内容。发现本地文件意外缺失时标记损坏并尝试恢复，绝不据此生成远端删除。文件写入失败时停止本轮，保留成功项和未提交内容，报告文件错误。

## 4. v1 请求契约

统一向 Admin 发送 `POST /api/gao_knowledge/sync/v1/{bundle}/{action}`，请求头为 `Accept: application/json`、`Content-Type: application/json` 和 `Authorization: Bearer <sync-token>`。Bundle 作为单个 URL 路径段编码。下表列出 JSON 字段，不额外发送本地 ID、文件内容、S3 key 或账号信息。方括号表示可选项。

| 动作 | 请求字段 | 成功结果与用途 |
| --- | --- | --- |
| `baseline` | 首次 `[limit]`，续页 `cursor, [limit]` | `scope, entries, complete, cursor`。固定首个检查点，只有末页游标可启动 changes。 |
| `changes` | `cursor, [limit]` | 与清单相同的信封，按响应顺序处理。本轮上界固定，末页游标用于下一轮。 |
| `download` | `scope, path, revision` | `bucket, key, version_id, sha256`。按此定位从 S3 下载。 |
| `stage` | `scope, request_id, size, sha256` | `bucket, key`。对完全相同的请求返回同一暂存位置。 |
| `commit` | 公共字段 `scope, request_id, action, path`，另按下表附加 | `committed: true, request_id, operation_id`，写入带 `revision`，删除带 `deleted: true`。 |
| `receipt` | `scope, request_id` | 恢复该次提交的结果，能推进服务端未完成的意图。回执不代表最新远端状态。 |

| commit.action | 附加字段 | 条件 |
| --- | --- | --- |
| `create` | `size, sha256` | 目标不存在，不发 expected_revision |
| `replace` | `expected_revision, size, sha256` | 目标仍为编辑基线版本 |
| `delete` | `expected_revision` | 目标仍为编辑基线版本，跳过 stage 和 S3 PUT |

分页默认 100 条，范围 1–500。`upsert` 含 `kind, operation_id, path, revision, size, sha256`。`delete` 仅含 `kind, operation_id, path`。客户端生成全局唯一 UUID 作为 `request_id` 并在相同提交的所有重试中复用。服务端返回的 `operation_id` 用于关联回执和变更、识别重放。两者都不表示顺序。协议未暴露数字变更序号。

路径遵循上游 `Path` 和 `Bundle.key` 规则。校验 UTF-8，禁止空段、点段、隐藏段、反斜线、NUL、绝对路径和盘符前缀。原样保留大小写和 Unicode，prefix 与路径合计最多 1024 字节，未知 prefix 时由服务端终检。S3 使用服务端提供的原始 key，按段编码一次，签名与实际发出的请求保持一致，覆盖空格、百分号、加号、非 ASCII 和非默认端口。

## 5. 首次全量、追赶与重建

```mermaid
sequenceDiagram
    participant App as gsmlg
    participant DB as 本地文件与 Drift
    participant API as Admin Sync v1
    participant S3 as ESS S3
    loop 直至 baseline.complete
        App->>API: baseline 首次或续页
        API-->>App: scope, entries, complete, cursor
        App->>DB: 同事务存清单页和续页位置
    end
    App->>DB: 切换完整清单并登记待下载项
    loop 直至 changes.complete
        App->>API: changes(cursor)
        API-->>App: 有序变更和新游标
        App->>DB: 同事务保存远端观测、待办和游标
    end
    loop 每个缺少的目标版本
        App->>API: download(scope, path, revision)
        API-->>App: bucket, key, version_id, sha256
        App->>S3: 签名 GET 指定版本
        S3-->>App: 原始字节
        App->>DB: 校验并复核最新目标及本地编辑后发布
    end
    App->>DB: 完成待办，核对全部可见路径
```

1. **收齐清单后再对账**。每页验证 scope 和结构，事务保存临时清单与续页位置。末页事务把完整代次和可用于 changes 的游标一起激活，登记差异。重建时仅在同一 scope 下用完整清单判断缺失，按远端不存在参与三方比较。中断、半页、403、下载 404 或扫描未就绪都不能推导删除。原有本地修改和未知提交独立保留。
2. **传输原件**。先追赶 changes，再分组下载，每组最多三个文件，相同摘要复用已校验内容或进行中的下载。`download` 摘要须与清单相同，S3 GetObject 的 `versionId` 必须使用返回的 `version_id`，包括字面字符串 `"null"`。流式落盘后核对实际长度并流式计算小写 SHA-256，通过后才发布。缺版本、短读或校验失败时丢弃临时文件、保留原件，拉取新观测再试。禁止回退到未指定版本的 GET。
3. **吸收并发变化**。每副本串行执行拉取与传输，避免两个阶段同时改写同一路径。提交后、版本不可用或摘要不匹配时追加一轮拉取与应用。长下载期间新增的其他变更在后续轮次追赶，游标已过期时按下项恢复。每页在一个事务中依次记录事件、更新目标、登记下载或冲突并保存游标。崩溃后从持久待办继续。相同路径有更新目标时放弃过期下载结果。旧版本不可用不能卡住拉取新版本的游标，也不能据此误报完成。对重复事件去重，但新一代 baseline 必须完整建表，不能因曾见过 operation_id 而跳过清单行。
4. **过期与重建**。完整一轮结束时游标有效期刷新为 24 小时，中间续页不续期。离线超过有效期、投影重建或游标无效时新建临时清单，保留活动视图、已校验文件、共同基线、离线操作、冲突和回执。按服务端响应判定失效。重建期间暂停新提交，避免把尚未对账的旧操作发往远端。只有完整新清单对账成功后才能切换，禁止把整库当成新建文件重新上传。
5. **完成判定**。通过末页游标至少拉取一轮 changes 至结束，检查每条最新观测都已落实或保留为可恢复的冲突。只有文件内容也满足第 1 节的条件才更新全量完成标记。网络中断时以文件为单位续传，未完成的单文件可重新下载，无需假设 v1 支持分片会话。

## 6. 双向同步与提交恢复

每轮按 **恢复未知提交 → 拉取到本轮末页 → 校验下载并比较 → 提交无冲突路径 → 有写入时再拉一轮确认** 执行。一个路径有结果未知的提交时，保留后续本地编辑并暂存该路径的新观测，待回执明确后按序核对。其他路径继续。同步中途暂停或退出，已发出的 commit 按结果未知处理，不能把取消网络请求视为撤销远端写入。

1. 只比较同一范围内的共同基线、本地意图和最新远端观测。未发出的连续编辑可合并为最后意图，未提交的新建随后删除可抵消。已开始网络提交的快照、请求 ID 与请求体不可变。
2. 发送前将 UUID、路径、scope、localSeq、内容引用、完整 commit JSON 和必要的 stage JSON 一并持久化。创建或替换时先 stage，再向返回的隐藏 key 签名 PUT 同一快照，长度和摘要必须一致。PUT 成功只说明暂存完成。若停在 stage 或 PUT，恢复时以原参数重新取得定位并用原快照重传。删除直接 commit。客户端没有正式路径 PUT、S3 DELETE 或暂存清理流程。
3. 发出 commit 前落盘「待确认」。成功时核对 request_id、committed、operation_id 和动作对应的结果，事务存回执及共同版本，只确认该 localSeq。若上传时用户又编辑，后续内容仍是待上传状态，下一次以已确认版本为基线。若已确认删除后又保存，下一次走 create。终态前保留上传快照，服务端暂存清理由运维核对意图后执行。
4. 超时、断网、进程退出或无法解析响应时，优先以原 scope 和 request_id 查 receipt。结果未定不换 ID。收到旧回执只确认那次操作，不把远端观测倒退到回执版本。按 operation_id 识别本机回显，仍处理其后的其他写入。若重建后已看不到该回显，按完整清单与确认后的基线比较。
5. 重命名分两步，先 create 新路径，确认后再按原 expected_revision 删除源路径。保存两步的依赖和进度，任一步冲突均保留已有内容，不承诺跨路径原子移动。

**例子**。A 在版本 R1 离线编辑，上传本地序号 7 时又保存了序号 8。服务端已将 7 提交为 R2，响应丢失，B 随后写出 R3。A 重启查到 R2 的回执，只确认 7。拉取时按事件顺序消费 R2 的本机回显一次，保留序号 8 和 R3 供比较。若没有 B 的写入，序号 8 可直接以 R2 为条件提交。两个分支都不会重复创建序号 7 的提交。

## 7. 冲突与故障处理

| 相对共同基线的状态 | 客户端行为 |
| --- | --- |
| 只有远端改变 | 下载校验后切换本地引用，明确删除时移除本地可见项。 |
| 只有本地改变 | 以原基线执行条件提交。文件意外丢失不算删除意图。 |
| 两边字节相同，或双方均明确删除 | 核实远端当前观测并确保没有未知提交后，更新共同基线，无需重复写入。摘要相同不能替代 revision 条件。 |
| 同路径并发创建或编辑且内容不同 | 固定本地快照，按版本取得远端副本。只暂停该路径，远端尚未取回时显示「等待远端版本」。 |
| 一方删除、另一方编辑，或远端同名重建且本地仍要改删 | 保留内容和删除意图或新版本。即使远端重建后摘要与旧基线相同，旧修改或删除也不能直接套用到新 revision。 |

冲突页同时展示路径、双方内容或删除状态，不超过 128 KiB 的可解码文本可对照查看，二进制或较大文件可分别导出。用户选择「采用远端」时先确认查看以来本地序号与远端观测都未变化。「保留本地」以用户看到的远端版本生成新请求，远端已删除则恢复为 create。「两份都留」保留远端原路径，将本地内容在用户指定的新路径登记为 create，在同一事务中保存新路径和解除原冲突，之后同步新文件。只有一份内容时提供恢复、保留删除或另存为。再次发生变化就重新比较，不按时间戳决定胜负。

| 响应或故障 | 恢复动作 |
| --- | --- |
| 202 `operation_pending` | 按未决处理，退避查 receipt，保留快照和原 ID。不能把所有 2xx 当成成功。 |
| 404 `not_found`（仅 receipt） | 在原范围重放完全相同的 commit。S3 404 进入版本恢复流程。 |
| 409 `staging_mismatch` | 先查 receipt。没有回执时按原 stage 补齐原字节再重放。若回执已记录终态失败，对账后换新 ID 重新 stage。 |
| 409 `revision_conflict` | `current` 为对象时按其 revision 下载，显式 null 表示缺失，字段省略表示未知，继续拉取或重建确认。冲突回执可能已过时，解决前复核。 |
| 409 `namespace_conflict` / `idempotency_conflict` | 前者处理文件与目录重名，后者冻结该操作核对原请求及回执。改变请求必须用新 ID，禁止自动换 ID 连续重试。 |
| 400 `invalid_cursor` / 410 `cursor_expired` | 保留本地工作，重新 baseline。若新 scope 不匹配则隔离。 |
| 409 `scope_changed` | 停止当前副本所有网络写入，核对部署、账号、Bundle 和存储代次，按第 2 节处理。 |
| 410 `version_unavailable` | 保留本地版本，拉取最新观测并重新校验。扫描尚未跟上时退避。 |
| 400 `invalid_input` / `invalid_path` | 保留原数据，提示修正字段或路径。未知响应结构停止相应操作，不跳过事件或推进错误页。 |
| 401 `unauthorized` / 403 `forbidden`、证书错误、S3 拒绝 | 按连接和 HTTP 状态区分 Bearer、Bundle、Origin、mTLS 与 S3 授权问题，暂停对应传输。错误体可能仅有 `message`。 |
| 503 `sync_not_ready` / `unavailable`、网络故障 | 保留进度，有限退避后等待重试。可能已送达的提交先查回执。 |

批量同步时，ESS 可能在默认限流下返回 `503 SlowDown`。客户端只对指定版本 GET 和同一快照的暂存 PUT 重试 HTTP 429/503，读取以秒为单位的 `Retry-After`，缺失时从 1 秒起指数退避，每次等待 1–30 秒，最多重试四次并重新签名。用户暂停可中断等待。`commit` 的结果始终按回执协议恢复。

## 8. 验收清单

以下是验收目标，实际验证范围见第 9 节。

1. **客户端契约**。固定六个动作的请求和响应样例，在假 Admin 与 S3 上校验字段、三种 commit、202、current 三态、签名路径和 `versionId=null`。验证两套凭据不串用，日志中心与崩溃报告不含正文、游标、签名或密钥。
2. **持久副本与全量下载**。用隔离 Drift 数据库和临时目录验证升级、空库、跨页清单、下载中远端增删改、过期重建、零字节及未引用资源。跨页与文件发布时强制退出，重启后逐路径比对大小及摘要，断网后全部可读。验证损坏、空间不足、名称碰撞、隐藏路径及共享资源不误删。
3. **双向提交与冲突 UI**。两个隔离副本同时离线增删改，交替联网，覆盖并发创建、编辑与删除竞争、同字节删除重建、上传中再编辑、提交后响应丢失、暂存不完整、回执重放、暂停与重启。逐项测试三种冲突选择和再次竞争。独立路径继续同步，未解决冲突不显示已同步。
4. **真实部署验收**。确认目标应用含 v1、已执行迁移 `20261212000000` 并完成首次全量扫描，具备真实 Bundle、专用令牌、设备可达的 ESS 地址及最小权限凭据。使用两个独立 App 副本与真实 ESS 验证签名 GET/PUT、正式路径写入被拒、条件写入、断线恢复和内外网切换。测试同账号换证、不同账号和存储代次隔离。Admin、MCP 和直接 S3 修改待扫描收敛后，两个副本与新清单精确路径、长度及 SHA-256 一致，再同步无重复提交或未变文件传输。

## 9. 本机验证与边界

本机环境为 Apple Silicon macOS 27.2.1、Flutter 3.50.1 和 Dart 3.14.0。验证数据与凭据均为测试专用。共通过 71 项测试，包含传输层 9 项、数据库 21 项、同步仓库 18 项（含 2 项真实服务联调）、BLoC 3 项、Provider 2 项、界面 17 项（含已有 Service/Audio 回归 11 项）和 macOS 原生集成 1 项。

| 路径 | 实测内容 |
| --- | --- |
| `app_api/gao_knowledge/test/knowledge_http_transport_test.dart` | 回环 HTTP 验证请求、签名、路径编码、重定向拒绝、限流恢复、错误脱敏和认证边界。 |
| `app_lib/database/test/knowledge_migration_test.dart` | 用磁盘 SQLite 从 v28 升级，重开数据库，检查原 Agent 知识条目及五张新表的值。 |
| `app_lib/knowledge/test/sync_test.dart` | 隔离 SQLite 和文件目录，模拟分页中断、游标过期、重启、回执丢失、编辑竞争、删除重建、作用域切换、损坏文件、重命名及孤立文件回收。 |
| `app_lib/knowledge/test/ess_local_test.dart` | 两个独立数据库连接本机真实 Admin v1 和 ESS，验证中文及特殊符号路径、二进制增删改、冲突解决、零字节文件、101 个文件分页逐个回读和删除。真实提交成功后丢弃首次响应，重开数据库后仅查一次回执，无重复提交。 |
| `app_bloc/knowledge/test/`、`app_lib/provider/test/knowledge_provider_test.dart`、`test/screens/service/gao_knowledge_screen_test.dart` | 订阅和释放、凭据遮蔽、暂停、过期编辑、窄屏双版本比较、保留双方和删除确认。 |
| `integration_test/gao_knowledge_macos_test.dart` | 原生 macOS 窗口加载 Service 子路由，使用隔离的系统安全存储、SQLite 与本地 HTTP 模拟服务。暂停后用编辑器离线保存中文，验证没有网络请求，恢复后只提交一次，第二副本读取到相同字节。 |

真实服务测试由本机隔离进程承载，采用 `gsmlg_umbrella@5e04dbd` 的 Admin Endpoint、路由、Guardian、PostgreSQL 17.12（迁移 `20261212000000`）与嵌入的 ESS `09da4ab`。测试账号直接写可见路径得到 HTTP 403。测试使用回环地址及临时凭据，结束后清理了服务及数据。复测时需要专用测试 Bundle，通过环境提供 `GAO_ADMIN`、`GAO_S3`、`GAO_BUNDLE`、`GAO_TOKEN`、`GAO_ACCESS_KEY`、`GAO_SECRET_KEY`。两个主机必须都是 `127.0.0.1`，否则该文件跳过联调。不要将端口转发到生产库。

在仓库根目录运行 `flutter test -d macos integration_test/gao_knowledge_macos_test.dart` 可独立复测原生交互，无需部署后端。正式 App 通过 `flutter build macos --debug` 单独构建。生产域名、外网 mTLS、内外网切换、强制杀进程和磁盘耗尽未实测。文件传输使用流，手动导入和导出仍会在内存中读取整个文件。进度显示清单的逻辑字节数，未预检磁盘剩余容量。

### 核对依据

- 上游 [Admin 路由](https://github.com/gsmlg-dev/gsmlg_umbrella/blob/5e04dbdbc319dc0f3533f741835dab3825408f27/apps/gsmlg_admin_web/lib/gsmlg/admin_web/router.ex)、[控制器](https://github.com/gsmlg-dev/gsmlg_umbrella/blob/5e04dbdbc319dc0f3533f741835dab3825408f27/apps/gsmlg_admin_web/lib/gsmlg/admin_web/controllers/gao_knowledge_sync_controller.ex)、[Sync](https://github.com/gsmlg-dev/gsmlg_umbrella/blob/5e04dbdbc319dc0f3533f741835dab3825408f27/apps/gsmlg_gao_knowledge/lib/gsmlg/gao_knowledge/sync.ex)、[Journal](https://github.com/gsmlg-dev/gsmlg_umbrella/blob/5e04dbdbc319dc0f3533f741835dab3825408f27/apps/gsmlg_gao_knowledge/lib/gsmlg/gao_knowledge/sync/journal.ex)、[Commit](https://github.com/gsmlg-dev/gsmlg_umbrella/blob/5e04dbdbc319dc0f3533f741835dab3825408f27/apps/gsmlg_gao_knowledge/lib/gsmlg/gao_knowledge/sync/commit.ex)。
- 上游 [部署手册](https://github.com/gsmlg-dev/gsmlg_umbrella/blob/5e04dbdbc319dc0f3533f741835dab3825408f27/docs/gao_knowledge/operator-runbook.md) 与 [集成测试源码](https://github.com/gsmlg-dev/gsmlg_umbrella/blob/5e04dbdbc319dc0f3533f741835dab3825408f27/scripts/test/gao_knowledge_flow.exs)。本机服务使用按后者配置的隔离测试环境。
- App 核对点包括第 3 节的现有入口、`app_lib/database/lib/src/database.dart`、`app_lib/secure_storage/lib/src/vault_repository.dart`、`app_api/route53/lib/src/aws_sig_v4_interceptor.dart` 和 `app_lib/logging/lib/src/capture/api_capture_interceptor.dart`。
