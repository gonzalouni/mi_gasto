# MiGasto + SplitVision — Presentation Guide / Guía de exposición

**File / Archivo:** `docs/MiGasto_Presentation.html`  
**Format / Formato:** 17-slide bilingual web presentation (English / Español). Works offline; the logo is embedded.

## Controls / Controles

- **Next / Siguiente:** `→`, `↓`, `Space`, `PageDown`, or toolbar `›`
- **Previous / Anterior:** `←`, `↑`, `PageUp`, or toolbar `‹`
- **Language / Idioma:** `L` or the **EN / ES** button in the bottom toolbar
- **Fullscreen / Pantalla completa:** `F` or the fullscreen button
- **Jump to slide:** click the progress dots or open `...#slide=7`
- **Force language by URL:** add `?lang=en` or `?lang=es`

## Presenter assignments / Reparto de expositores

| Presenter | Role | Slides |
|---|---|---|
| **Angel Vargas** | Product & Market | 01–05 (opening, problem, solution, market, personal finance) |
| **Gonzalo Albornoz** | Architecture & OCR | 06–10 (SplitVision overview, user journey, architecture, technical flow, receipt OCR) |
| **Farid Zamudio** | Algorithms, Quality & Growth | 11–16 (payments, Hamilton, debts & groups, quality, business model, roadmap) |
| **All three** | Closing | 17 |

**Suggested total time:** 12–15 minutes (≈45–60 seconds per slide; 17 is the closing).  
**Idioma de la exposición:** inglés. El botón **ES** permite mostrar la misma presentación en español para preguntas o para el público local.

---

# Slide-by-slide script / Guion por diapositiva

## 01 — Cover (Angel Vargas)
**EN:** Good morning. MiGasto was born from a very everyday problem: recording expenses is tedious, and splitting a bill among friends usually ends in WhatsApp screenshots and mental math. We built one Flutter app that solves both: clear personal finance and SplitVision, which turns a receipt photo into a split, collected and reconciled bill in seconds. Today we will cover the product, the architecture and the business opportunity. I am Angel Vargas, joined by Gonzalo Albornoz and Farid Zamudio.

**ES:** Buenos días. MiGasto nace de un problema muy cotidiano: registrar gastos es tedioso y dividir una cuenta entre amigos termina en capturas de WhatsApp y cálculos mentales. Construimos una app Flutter que resuelve ambas cosas: finanzas personales claras y SplitVision, que convierte la foto de una boleta en una cuenta dividida, cobrada y conciliada en segundos. Hoy veremos producto, arquitectura y oportunidad de negocio. Soy Angel Vargas y me acompañan Gonzalo Albornoz y Farid Zamudio.

**Code / Código:** `lib/main.dart` — `MultiProvider` with 7 providers and `MaterialApp(locale: Locale('es','PE'))`.

## 02 — The problem (Angel Vargas)
**EN:** The problem has three layers. First, spreadsheets and generic apps ignore payday and the real rhythm of the month. Second, budgets warn too late: users discover they overspent after crossing the limit. Third, shared bills are a social friction problem: receipt photos, mental math, lost cents and awkward collections. The opportunity is an everyday app, local and social, simple to record and smart to split. In code, we start with a typed `AppTransaction` model that separates income, expense and transfer.

**ES:** El problema tiene tres capas. Primero, las hojas de cálculo y apps genéricas ignoran el día de pago y el ritmo real del mes. Segundo, los presupuestos avisan tarde: uno se entera de que gastó de más cuando ya cruzó el límite. Tercero, las cuentas compartidas son fricción social: fotos de boletas, cálculos mentales, centavos perdidos y cobros incómodos. La oportunidad es una app cotidiana, local y social. En código partimos de un modelo tipado `AppTransaction` que separa ingreso, gasto y transferencia.

**Code / Código:** `lib/models/transaction.dart` — `type`, `amount`, `accountId`, `categoryId`, `toAccountId`.

## 03 — The solution (Angel Vargas)
**EN:** MiGasto packages two complementary products. Personal finance gives accounts, payday-aware budgets, recurring items, visual reports and PDF/Excel export. SplitVision handles group expenses with receipt OCR, exact splitting and verified Yape/Plin collections. The promise: record in seconds, understand the month, collect without friction. One key engineering decision: balances are derived from transactions, never stored separately, so numbers cannot drift out of sync.

**ES:** MiGasto empaqueta dos productos complementarios. Finanzas personales ofrece cuentas, presupuestos según día de pago, recurrentes, reportes visuales y exportación PDF/Excel. SplitVision resuelve gastos grupales con OCR de boletas, reparto exacto y cobros Yape/Plin verificados. La promesa: registrar en segundos, entender el mes y cobrar sin fricción. Una decisión clave: los saldos se derivan de los movimientos, no se almacenan, evitando inconsistencias.

**Code / Código:** `lib/utils/calculations.dart` — `accountBalance()`.

## 04 — Market (Angel Vargas)
**EN:** Our initial user is Spanish-speaking, starting in Peru, and lives money in two dimensions: personal and group. Young professionals and students want order without friction; couples and families need visibility; friends, trips and groups need fair splitting and easy collection. The app is localized in Spanish and supports PEN, USD and EUR, which lowers expansion work across Latin America.

**ES:** Nuestro usuario inicial es hispanohablante, empezando en Perú, y vive el dinero en dos planos: personal y grupal. Jóvenes profesionales y universitarios quieren orden sin fricción; parejas y familias necesitan visibilidad; amigos, viajes y grupos necesitan reparto justo y cobro fácil. La app está localizada en español y soporta PEN, USD y EUR, lo que facilita la expansión en Latinoamérica.

**Code / Código:** `lib/main.dart` — `Locale('es', 'PE')`; `SettingsProvider` — configurable currency.

## 05 — Personal finance (Angel Vargas)
**EN:** The personal finance side answers three questions: how much do I have, where did it go, and at what pace am I spending? Budget periods start on the user's payday, not necessarily day one. Besides spent, the app calculates expected spend by today and projects the end of the period; alerts fire only when crossing 80% or 100%. Reports become decisions: category, day, calendar, trends, cash flow and annual summary, exportable to PDF or Excel.

**ES:** La parte personal responde tres preguntas: cuánto tengo, en qué se va y a qué ritmo gasto. El periodo presupuestal empieza el día de pago, no necesariamente el día 1. Además de lo gastado, calcula el gasto esperado a hoy, proyecta el cierre y alerta solo al cruzar 80% o 100%. Los reportes se vuelven decisiones: categoría, día, calendario, tendencias, flujo y resumen anual, exportables a PDF o Excel.

**Code / Código:** `BudgetStatus`: `expectedByNow`, `projectedTotal`, `isOverPace`, `reached80`.

## 06 — SplitVision overview (Gonzalo Albornoz)
**EN:** SplitVision is our strongest differentiator. Four moments: create or join a group; scan the receipt; assign who shares each item and who paid; then collect or pay. The user does not calculate anything: the app guides every step. In the data model, every `SplitItem` knows its assignees and payer, so the split is traceable and recalculated in real time whenever someone taps a name.

**ES:** SplitVision es nuestro mayor diferenciador. Cuatro momentos: crear o unirse a un grupo; escanear la boleta; asignar quién comparte cada ítem y quién pagó; y cobrar o pagar. El usuario no calcula nada: la app guía cada paso. En el modelo, cada `SplitItem` conoce a sus participantes y pagador, así el reparto es trazable y se recalcula al instante cuando alguien toca un nombre.

**Code / Código:** `lib/split_vision/models/split_models.dart` — `SplitItem`, `SplitSession`.

## 07 — User journey (Gonzalo Albornoz)
**EN:** Let's walk through the journey. The user enters with DNI through a single auth gate. The home screen shows the month overview: balance, savings rate, daily average and transactions. From there they record an expense or enter SplitVision. Inside a group they scan the receipt, review items and finally assign shares, simplify debts and pay or collect. The widget tree is explicit, which keeps navigation easy to understand and extend.

**ES:** Recorramos el journey. El usuario entra con DNI por un único auth gate. El home muestra el resumen del mes: balance, tasa de ahorro, promedio diario y movimientos. Desde ahí registra un gasto o entra a SplitVision. En el grupo escanea la boleta, revisa ítems y finalmente asigna partes, simplifica deudas y paga o cobra. El árbol de pantallas es explícito, lo que facilita entender y extender la navegación.

**Code / Código:** `_MiGastoAuthGate → HomeScreen → AddTransactionScreen / SplitVisionHomeScreen → SplitSessionDetailScreen → OcrReviewScreen / SmartPaymentSheet`.

## 08 — Architecture (Gonzalo Albornoz)
**EN:** The architecture is separated into four layers. The UI observes providers and dispatches actions; it knows nothing about SQL or HTTP. Seven `ChangeNotifier` providers orchestrate state and delegate rules to pure utilities and services: calculations, `HamiltonSplitter`, `SplitApiClient`, export and backup. Persistence is local SQLite with two databases, one for personal finance and one for SplitVision; the cloud is optional. This separation lets us test business rules without an emulator.

**ES:** La arquitectura se separa en cuatro capas. La UI observa providers y dispara acciones; no conoce SQL ni HTTP. Siete providers `ChangeNotifier` orquestan el estado y delegan reglas a utilidades y servicios puros: cálculos, `HamiltonSplitter`, `SplitApiClient`, exportación y respaldo. La persistencia es SQLite local con dos bases, una personal y una de SplitVision; la nube es opcional. Esta separación permite probar las reglas sin emulador.

**Code / Código:** `lib/main.dart` — `MultiProvider` with 7 providers.

## 09 — Technical flow (Gonzalo Albornoz)
**EN:** The app has to feel instant. When the user saves a session, state in memory updates and the UI redraws immediately. Real persistence to SQLite and optional cloud sync run in a serialized promise queue: `_writeQueue`. That keeps writes ordered and avoids race conditions without blocking the interface. Also, signing in clears sessions from any previous account, so each user sees only their own data.

**ES:** La app debe sentirse inmediata. Cuando el usuario guarda una sesión, el estado en memoria se actualiza y la UI se redibuja al instante. La persistencia real a SQLite y la sincronización opcional con la nube corren en una cola serializada: `_writeQueue`. Eso ordena las escrituras y evita carreras sin bloquear la interfaz. Además, al iniciar sesión se limpian sesiones de una cuenta anterior; cada usuario ve solo lo suyo.

**Code / Código:** `SplitVisionProvider.saveSession()` + `_enqueueWrite()`; SQLite and optional API.

## 10 — Receipt OCR (Gonzalo Albornoz)
**EN:** Receipt OCR is a workflow with a human in the loop, not a black box. The client uploads the photo as multipart to `/api/receipts/upload`. The backend runs Tesseract OCR and returns items and merchant. The client normalizes quantities and prices, filters invalid items and opens `OcrReviewScreen`, where the user can edit, remove, add missing items and zoom the receipt. This is critical for trust: AI accelerates, but the user keeps control.

**ES:** El OCR de boletas es un flujo con humano en el loop, no una caja negra. El cliente sube la foto por multipart a `/api/receipts/upload`. El backend ejecuta OCR con Tesseract y devuelve ítems y comercio. El cliente normaliza cantidades y precios, filtra ítems inválidos y abre `OcrReviewScreen`, donde el usuario edita, elimina, agrega faltantes y amplía la boleta. Es clave para la confianza: la IA acelera, pero el usuario mantiene el control.

**Code / Código:** `SplitApiClient.uploadReceiptForOcr()`; `OcrReviewScreen`; `price > 0` filter.

## 11 — Payments & proof OCR (Farid Zamudio)
**EN:** SplitVision understands that paying and collecting are different experiences. If I owe, the app helps me pay: copy the amount, open Yape or Plin directly with the collector's QR, then validate my screenshot. If I am owed, it helps me collect: send a reminder with the amount and number, then verify the received proof. Proof OCR reads wallet, amount and operation code, hashes the image to detect duplicates and compares the amount against the expected debt before allowing save.

**ES:** SplitVision entiende que pagar y cobrar son experiencias distintas. Si yo debo, la app facilita el pago: copio el monto, abro Yape o Plin directo con el QR del cobrador y valida mi captura. Si me deben, facilita el cobro: envío recordatorio con monto y número y verifico la captura recibida. El OCR lee billetera, monto y código de operación, usa el hash de imagen para detectar duplicados y compara el monto contra la deuda esperada antes de guardar.

**Code / Código:** `POST /api/payments/ocr-voucher`; `VoucherOcrResult` (`isDuplicate`, `amountMatches`, `verified`); `currentUsername` role check.

## 12 — Hamilton method (Farid Zamudio)
**EN:** Splitting 100 between three people seems trivial until cents appear: 33.33 each leaves one cent missing. Someone has to get 33.34, and that choice must be fair and deterministic. We use the Hamilton largest-remainder method: work in integer cents, compute exact quotas, take the floor and give leftover cents to the largest remainders. The sum always matches the total exactly. It is a pure function, easy to test.

**ES:** Dividir 100 entre tres parece trivial hasta que aparecen los centavos: 33.33 para cada uno deja un centavo faltante. Alguien debe recibir 33.34, y esa elección debe ser justa y determinista. Usamos el método de Hamilton de mayor resto: trabajamos en centavos enteros, calculamos cuotas exactas, tomamos la parte entera y repartimos los centavos sobrantes entre los mayores residuos. La suma siempre coincide exactamente con el total. Es una función pura, fácil de testear.

**Code / Código:** `HamiltonSplitter.distributeProportionally()`.

## 13 — Debts & groups (Farid Zamudio)
**EN:** After splitting, there may be many crossed debts. Instead of everyone paying everyone, we calculate each person's net balance and match debtors with creditors to produce the minimum number of transfers. Fewer transfers means less friction and lower fees. In parallel, groups sync with the backend: users join with a six-character code or invitation, participants merge cleanly without duplicates and sessions are isolated per account.

**ES:** Después de repartir puede haber muchas deudas cruzadas. En vez de que todos le paguen a todos, calculamos el saldo neto de cada persona y emparejamos deudores con acreedores para producir el mínimo de transferencias. Menos transferencias es menos fricción y menos comisiones. En paralelo, los grupos se sincronizan con el backend: se entra con código de 6 caracteres o invitación, los participantes se fusionan sin duplicados y las sesiones se aíslan por cuenta.

**Code / Código:** `HamiltonSplitter.simplifyGroupDebts()`; `/api/reparto/sync`, `/api/events`.

## 14 — Quality & trust (Farid Zamudio)
**EN:** For a financial product, trust is part of the value proposition. The app is local-first: personal data lives in SQLite on the phone, backup is portable JSON and SplitVision sessions are isolated per account. Quality is backed by 40 automated tests covering calculations, budgets, recurrence, Hamilton, the receipt state machine, models and SVG icons; `flutter analyze` is clean. Even visual details are covered: charts calculate their axes to avoid overlapping labels.

**ES:** Para un producto financiero, la confianza es parte de la propuesta de valor. La app es local-first: los datos personales viven en SQLite en el teléfono, el respaldo es JSON portable y las sesiones de SplitVision están aisladas por cuenta. La calidad se sostiene con 40 pruebas automatizadas que cubren cálculos, presupuestos, recurrencia, Hamilton, la máquina de estados del comprobante, modelos e iconos SVG; `flutter analyze` está limpio. Hasta los detalles visuales están cubiertos: los gráficos calculan sus ejes para no solapar etiquetas.

**Code / Código:** `test/` — 40 tests passing; `reports_screen.dart` custom chart axis.

## 15 — Business model (Farid Zamudio)
**EN:** The proposed model is freemium. The free tier maximizes adoption: local records, essential reports and one SplitVision group to try it. Pro unlocks recurring value: expanded OCR, cloud backup and sync, advanced reports and export, notifications and themes. Longer term, Groups Plus or B2B2C licenses monetize organizers. The North Star metric is weekly active value: users who record an expense or create a group every week. This is a proposed monetization to validate with pilot users. The architecture already decouples settings and services, so plan limits can be enabled with feature flags without rewriting screens.

**ES:** El modelo propuesto es freemium. El plan gratuito maximiza adopción: registro local, reportes esenciales y un grupo SplitVision para probarlo. Pro desbloquea valor recurrente: OCR ampliado, respaldo y sincronización en nube, reportes y exportación avanzados, notificaciones y temas. A futuro, Grupos Plus o licencias B2B2C monetizan organizadores. La métrica norte es valor semanal: usuarios que registran un gasto o crean un grupo cada semana. Es una propuesta a validar con usuarios piloto. La arquitectura ya desacopla configuración y servicios, así los límites de plan se activan con feature flags sin reescribir pantallas.

**Code / Código:** `SettingsProvider`; decoupled services ready for feature flags.

## 16 — Roadmap (Farid Zamudio)
**EN:** The roadmap builds on what already exists. Now we have local finance, reports, PDF/Excel export, receipt OCR and Yape/Plin payments with OCR verification. In the next 0 to 3 months we prioritize trust and accessibility: local mode without an account, PIN or biometrics, encrypted backup and local notifications. In 3 to 12 months we scale with offline OCR, per-account multicurrency, savings goals, a web dashboard and insights. Every iteration is validated with static analysis and the full test suite.

**ES:** La hoja de ruta se apoya en lo que ya existe. Ahora tenemos finanzas locales, reportes, exportación PDF/Excel, OCR de boletas y pagos Yape/Plin con verificación OCR. En los próximos 0 a 3 meses priorizamos confianza y accesibilidad: modo local sin cuenta, PIN o biometría, respaldo cifrado y notificaciones locales. En 3 a 12 meses escalamos con OCR offline, multi-moneda por cuenta, metas de ahorro, dashboard web e insights. Cada iteración se valida con análisis estático y la suite completa de pruebas.

**Code / Código:** next milestone pseudo-code: optional local mode + PIN/biometrics in `_MiGastoAuthGate`.

## 17 — Closing (All three / Los tres)
**EN:** To close: MiGasto is not just an expense tracker. It is a daily trust tool with a strong social differentiator. The technical base is already built: Flutter, clear state management, local SQLite, automated tests and an OCR flow with human control. The opportunity is to scale acquisition and monetization with an experience people use every week. We are looking for pilot users, partnerships and capital to grow. Thank you — we are happy to take questions. We are Angel Vargas, Gonzalo Albornoz and Farid Zamudio.

**ES:** Para cerrar: MiGasto no es solo una app de gastos. Es una herramienta de confianza diaria con un diferenciador social fuerte. La base técnica ya está construida: Flutter, estado claro, SQLite local, pruebas automatizadas y un flujo OCR con control humano. La oportunidad es escalar adquisición y monetización con una experiencia que la gente usa cada semana. Buscamos usuarios piloto, alianzas y capital para crecer. Gracias; quedamos atentos a preguntas. Somos Angel Vargas, Gonzalo Albornoz y Farid Zamudio.

**Code / Código:** `$ flutter test → +40: All tests passed!`

---

## Quick Q&A backup / Respuestas rápidas

- **Is the OCR offline?** Not yet; receipt OCR uses the backend OCR service. Offline OCR is on the roadmap (Slide 16). The finance module and stored sessions remain local-first.
- **What happens if the server is down?** Finance works locally; SplitVision persists sessions in SQLite and syncs when the server is available.
- **How do you prevent rounding disputes?** Integer cents + Hamilton largest remainder (Slide 12); the sum always equals the total.
- **How do you prevent fake payment screenshots?** OCR extracts wallet, amount, operation code and image hash; duplicates and amount mismatches are flagged before saving (Slide 11).
- **How is privacy handled?** Personal finance data stays in SQLite on the device; sessions are isolated per authenticated account; backup is portable JSON.
- **How will you make money?** Proposed freemium: Free, Pro subscription and future Groups Plus / B2B2C licenses (Slide 15).
