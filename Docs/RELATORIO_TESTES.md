# Relatório de Testes e Verificação — Câmera Pro (`v1.0.0`)

Este documento registra todos os testes automatizados executados no pipeline oficial de CI (`macos-15` / Xcode / iOS Simulator), a verificação do binário e do pacote `CameraPro.ipa` (`Release-iphoneos` `arm64`), os testes auxiliares realizados em ambiente de desenvolvimento e os cenários que exigem validação em hardware físico (iPhone real + SideStore/TrollStore).

---

## 1. Ambiente de Compilação e Testes (CI Verificado)

| Item | Valor Verificado |
| --- | --- |
| **Workflow / Execução GitHub Actions** | [`50343600393`](https://github.com/Gssgabi/CameraPro/actions/runs/50343600393) (`build-ipa.yml`, commit `484285d`) |
| **Runner** | GitHub Actions `macos-15` (Apple Silicon `arm64`, macOS Sequoia) |
| **Xcode / Build** | `Xcode 26.3` (`Build 17C529`) |
| **SDKs** | `iOS 26.2 SDK` (`iphoneos`) e `iPhoneSimulator 26.2 SDK` |
| **XcodeGen** | `2.49.0` (geração de `CameraPro.xcodeproj` a partir de `project.yml`) |
| **Dispositivo do Simulador (`XCTest`)** | `iPhone 16 Pro` — `iOS 18.5` (`arm64`, UDID `159E10C2-4335-4C2A-8EC6-2F0DE672A59D`) |
| **Data da execução** | `2026-12-18T17:00Z` – `17:05Z` (duração total do job: `9m5s`) |

---

## 2. Compilação Offline dos Shaders Metal (`xcrun -sdk iphoneos metal`)

Todos os 6 arquivos fonte `.metal` em `CameraPro/Shaders/` (espelhados em `Packages/CameraProCore/Sources/CPMetalPipeline/Shaders/`) foram compilados individualmente para `.air` e ligados em `default.metallib` usando `xcrun -sdk iphoneos metal` e `xcrun -sdk iphoneos metallib`, com **0 erros e 0 avisos**:

1. `CinematographicEffects.metal` (Halation 7 parâmetros, Bloom/Deep Glow, Film Grain orgânico temporal, Black Mist/Difusão, Lens Flare/Anamorphic, Aberração Cromática, Gate Weave, Film Flicker, Film Burn, Poeira/Riscos)
2. `ColorLab.metal` (Pipeline linear 16/32-bit float, Exposição, Contraste, HSL, Lift/Gamma/Gain/Offset, Split Toning, Claridade, Textura, Dehaze, Curves LUT)
3. `ColorSpaceAndLog.metal` (Conversões de curva de transferência e matrizes de gamut para Apple Log, Apple Log 2, `CPLog10`, `CPLog8`, HLG BT.2020, V-Log, S-Log/2/3, C-Log/2/3, Blackmagic Film, D-Log/M, LogC, ACEScg, Rec.709, Display P3, Rec.2020)
4. `MaskAndScopes.metal` (Álgebra de máscaras — add/subtract/intersect/invert/feather — Waveform, Vectorscope, RGB Parade, Histograma, False Color, Zebras, Focus Peaking, Gamut/Clipping Warning)
5. `OffcutAndCreativeShaders.metal` (Liquid Glass, Frosted Glass, Glass Refraction, Liquid Rays, God Rays, Halftone / Halftone CMYK, Warp/Fluid Ripple, Slice Shift, Chromatic/Prismatic Distortion, Mirroring, Pixelate)
6. `RestorationAndStabilize.metal` (FSR Metal EASU/RCAS, warp espacial/rolling shutter, deblur/redução de ruído espacial-temporal, flicker normalization)

* Artefato intermediário verificado: `build/metal_check/default.metallib` (`133K`).
* Artefato embutido no app Release final: `Payload/CameraPro.app/default.metallib` (`151.860` bytes).

---

## 3. Suíte Automatizada `XCTest` (`CameraProTests.xctest`)

A suíte `CameraProComprehensiveTests` foi executada na íntegra no Simulador iOS (`iPhone 16 Pro`, `OS 18.5`) após compilação completa dos 13 módulos do pacote Swift `CameraProCore`, do binário `CameraPro` e do bundle de testes `CameraProTests.xctest`.

**Resultado oficial do `xcodebuild test`:**
- `Test Suite 'All tests' passed at 2026-12-18 17:02:59.931.`
- **`Executed 11 tests, with 0 failures (0 unexpected) in 4.091 (4.104) seconds`**
- **`** TEST SUCCEEDED **`**

| Caso de Teste (`CameraProComprehensiveTests`) | Duração | Escopo Verificado | Status |
| --- | --- | --- | --- |
| `testAllLogAndColorProfileRoundTrips` | `0,002s` | Round-trip matemático das curvas de transferência (Apple Log/2, CPLog10, CPLog8, HLG, PQ, V-Log, S-Log/2/3, C-Log/2/3, Blackmagic Film, D-Log/M, LogC, ACEScct, Rec.709, Flat) | Passou |
| `testGamutMatrixInvertibilityAndACEScgRoundTrip` | `0,004s` | Invertibilidade e precisão de matrizes de gamut (`Rec.709`, `Display P3`, `Rec.2020`, `ACEScg`, `V-Gamut`, `S-Gamut3.Cine`, `AWG3`) | Passou |
| `testBundledLUTPackDecodesAllEntriesWithoutNaN` | `3,347s` | Decodificação integral de todas as **1.124 LUTs** de `CameraProLUTs.lutpack` + índice `CameraProLUTCatalog.json`, sem valores `NaN`/`Inf` | Passou |
| `testCubeParserExporterAndIntensity0To200Percent` | `0,085s` | Parser/exportador `.cube` 1D/3D, validação de domínio e mistura de intensidade `0%` a `200%` | Passou |
| `testHaldCLUT16BitPNGAndLightroomXMPSeparation` | `0,169s` | Codificação/decodificação HaldCLUT PNG de 16 bits, parsing de presets Lightroom `.xmp` e separação automática entre LUT representável e ajustes locais/não-LUT | Passou |
| `testEffectRegistryMetalPipelineAndScopesExecution` | `0,342s` | Catálogo central de efeitos (`533` shaders catalogados + `36` descritores nativos = `569`), renderização GPU `rgba16Float`, scopes (Histograma/Waveform) e FSR | Passou |
| `testSmartMaskAlgebraAndKeyframes` | `0,004s` | Operações de máscara (união, subtração, interseção, inversão, feather), suavização temporal e interpolação de keyframes | Passou |
| `testAutoModeUniversalSceneEvaluationAndNaturalnessGuard` | `0,004s` | Análise automática de cena sem presets fixos e travas de naturalidade (evita saturação excessiva, pele artificial ou aplicação indevida de halação/grão) | Passou |
| `testAutoStabilizeDeflickerHDRAndFocusStack` | `0,012s` | Pipeline de estabilização giroscópica/óptica, detecção de flicker, fusão HDR e Focus Stacking | Passou |
| `testRNNoiseCAudioDenoiserAndSafetyTrack` | `0,027s` | Inicialização do motor C `xiph/rnnoise` com `rnnoise_weights.bin`, atenuação de ruído estacionário e pista de segurança em `-12 dB` | Passou |
| `testSidecarNonDestructiveFCPXMLOTIOAndAutoEdit` | `0,094s` | Gravação não destrutiva `.cpsidecar.json` com timestamps, exportação de timeline FCPXML / OpenTimelineIO (DaVinci Resolve / Premiere) e detecção de cenas/silêncios | Passou |

---

## 4. Verificação do Pacote IPA (`Release-iphoneos` `arm64`)

O arquivo `CameraPro.ipa` foi compilado em modo `Release` (`-sdk iphoneos -destination "generic/platform=iOS"`), assinado em modo ad-hoc para empacotamento SideStore/TrollStore (`codesign --force --deep --sign -`) e verificado tanto no macOS quanto no Linux após download dos artefatos do CI:

| Verificação | Resultado |
| --- | --- |
| **Tamanho do arquivo** | `37.561.276` bytes (~35,8 MiB) |
| **SHA-256** | `05453bf75e1f186fb5181e2d94399b9009e7cbc5ed46fc1c0225ee1c29566451` |
| **Arquitetura do executável (`Payload/CameraPro.app/CameraPro`)** | `Mach-O 64-bit arm64 executable` (`4.773.216` bytes) |
| **Bundle ID (`Payload/CameraPro.app/Info.plist`)** | `com.camerapro.ios` (`970` bytes), validado com `plutil` |
| **Regra de estrutura de bundle Apple** | Confirmada ausência do diretório proibido `Payload/CameraPro.app/Resources/` |
| **Biblioteca Metal compilada** | `Payload/CameraPro.app/default.metallib` (`151.860` bytes) + fontes `.metal` em `CameraProCore_CPMetalPipeline.bundle/Shaders/` |
| **Biblioteca integral de LUTs** | `Payload/CameraPro.app/LUTPack/CameraProLUTs.lutpack` (`38.345.316` bytes) + `CameraProLUTCatalog.json` (`628.041` bytes) |
| **Catálogos e auditoria** | `Payload/CameraPro.app/Catalogs/ShaderEffectCatalog.json` (`506.899` bytes) + `RepositoryAudit.json` (`50.860` bytes) |
| **Pesos neurais de áudio RNNoise** | `Payload/CameraPro.app/CameraProCore_CPAudioAndAI.bundle/rnnoise_weights.bin` (`14.751.424` bytes) |
| **Manifesto SideStore** | `sidestore-source.json` gerado com tamanho exato e URL direta da Release `v1.0.0` |

---

## 5. Verificações Complementares em Ambiente de Desenvolvimento

* **Motor C `xiph/rnnoise` nativo**: compilação direta em C (`gcc`) testada com sinal de teste de ruído estacionário de dois tons + pesos reais `rnnoise_weights.bin`, confirmando atenuação de `-7,3 dB` para `-30,02 dB`.
* **Prévia visual da interface (`HTML` + captura Retina em Chromium headless)**: renderização verificada nas 4 telas principais (Câmera Pro HUD, Editor Studio, Biblioteca de 1.124 LUTs + 533 Shaders, e Guia de Instalação SideStore/TrollStore).

---

## 6. Escopo Não Coberto pelo Simulador (Requer iPhone Físico)

Como o ambiente de CI executa em macOS remoto com Simulador iOS (sem sensor físico de câmera, microfone físico ou barramento USB-C/Lightning real), os recursos dependentes de hardware precisam de validação diretamente no iPhone após o sideload:

1. **Captura física por sensor e lentes**: Apple Log / Apple Log 2 (em modelos Pro compatíveis), ProRAW, ProRes / ProRes RAW, HLG 10 bits -> `CPLog10` no iPhone 12 Pro (`iPhone13,3`), troca assistida de lentes, modo Macro, Flash/iluminação auxiliar, MultiCam simultâneo e gravação direta em SSD externo.
2. **Estabilização e movimento real**: leitura contínua de giroscópio em alta frequência via `CoreMotion`, Pré-REC de 6 segundos em gravação prolongada, consumo de bateria/temperatura e proteção contra falta de armazenamento em uso real de campo.
3. **Sideload e renovação**: instalação via **SideStore** (Windows + iPhone) ou **TrollStore** (quando a versão do iOS for compatível com a falha CoreTrust), além da execução da automação de renovação de 7 dias pelo aplicativo **Atalhos** no iPhone físico.
4. **Áudio externo, controle remoto e transmissão**: gravação 48/96 kHz com interface externa, outro iPhone como microfone/monitor sem fio e transmissão ao vivo real para servidor RTMP/SRT externo.
