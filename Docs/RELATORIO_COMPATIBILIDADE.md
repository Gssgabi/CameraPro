# Relatório de Compatibilidade por Hardware e iOS — Câmera Pro

O **Câmera Pro** detecta dinamicamente em tempo real via [`HardwareCapabilityProfiler`](file:///home/antigravity/Gssgabi/CameraPro/Packages/CameraProCore/Sources/CPCoreModels/HardwareCapabilityProfiler.swift) as capacidades reais do chip, GPU Metal, memória disponível, sensores, lentes, formatos `AVFoundation` e versão do iOS, **sem jamais exibir controles simulados como capacidades físicas do sensor**.

---

## 1. Matriz de Compatibilidade por Modelo de iPhone

| Modelo | Chip / GPU | Captura Máxima de Cor & Log | Bit Depth Sensor → Interno → Exportação | ProRAW / RAW | ProRes Vídeo | MultiCam & LiDAR |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **iPhone XS / XR** | A12 (Apple5) | SDR P3/Rec.709 → `CPLog8` / `CPFlat` | 8-bit → 16-bit Float → 8-bit H.264 / 10-bit HEVC | Bayer RAW | Não | MultiCam limitado / Sem LiDAR |
| **iPhone 11 / 11 Pro** | A13 (Apple6) | SDR P3/Rec.709 → `CPLog8` / `CPFlat` | 8-bit → 16-bit Float → 10-bit HEVC / H.264 | Bayer RAW | Não | MultiCam Front+Rear / Sem LiDAR |
| **iPhone 12 Pro / 12 Pro Max** *(Foco Especial)* | A14 (**Apple7**) | **HDR HLG BT.2020 10-bit nativo → `CPLog10` calibrado** | **10-bit HLG** → **16-bit Float ACEScg** → **10-bit HEVC Main10** | **12-bit Apple ProRAW + Bayer RAW** | Não nativo | **LiDAR Real + MultiCam + 3 Lentes** |
| **iPhone 13 Pro / 14 Pro** | A15 / A16 (Apple7/8) | HDR HLG 10-bit → `CPLog10` | 10-bit HLG → 16-bit Float → ProRes 422 HQ / HEVC 10-bit | **12-bit ProRAW** | **ProRes 422 HQ** (interna 4K30/1080p) | **LiDAR + Macro (0.5x AF) + MultiCam** |
| **iPhone 15 Pro / 16 Pro / 17 Pro** | A17 Pro / A18 Pro / A19 Pro (Apple9+) | **Apple Log / Apple Log 2 nativos** + HLG 10-bit | **10-bit Apple Log** → **16/32-bit Float** → **ProRes 422 HQ** | **12-bit/48MP ProRAW** | **ProRes 422 HQ até 4K60/120 em SSD USB-C** | **LiDAR + Macro + Áudio Espacial + SSD Externo USB-C** |

---

## 2. Atenção Especial ao iPhone 12 Pro (Seções 6 e 46)

O **iPhone 12 Pro** (`iPhone13,3`, chip A14 Bionic) não recebe `AVCaptureColorSpace.appleLog` nativo da Apple (restrito pela Apple ao iPhone 15 Pro e posteriores). Em vez de simular Log com um filtro desbotado de 8 bits, o **Câmera Pro** adota a arquitetura tecnicamente mais fiel possível no hardware do iPhone 12 Pro:

1. **Entrada Real de 10 Bits:** seleciona automaticamente os formatos `AVCaptureDevice.Format` com `kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange` e `supportedColorSpaces` contendo **`.HLG_BT2020`** (captura HDR Dolby Vision / HLG nativa de 10 bits por canal da câmera do iPhone 12 Pro).
2. **Decodificação Biplanar Direta em GPU:** o kernel [`cpDecodeYCbCrBiplanarToLinear`](file:///home/antigravity/Gssgabi/CameraPro/CameraPro/Shaders/ColorSpaceAndLog.metal) lê os planos Luma 10-bit (`r16Unorm`) e Chroma 10-bit (`rg16Unorm`) e aplica a EOTF inversa oficial **ARIB STD-B67 (HLG)** + matriz BT.2020 → linear em **`.rgba16Float`**.
3. **Codificação Matemática para `CPLog10`:** aplica a função logarítmica calibrada `a·log10(L + b) + c` (documentada em [`ColorTransferFunctions.swift`](file:///home/antigravity/Gssgabi/CameraPro/Packages/CameraProCore/Sources/CPColorManagement/ColorTransferFunctions.swift)) com LUT técnica dedicada `tech_cplog10_to_rec709` e LUT de monitoramento `mon_cplog10_filmic_709`.
4. **Transparência Total:** a UI exibe explicitamente os três níveis distintos — *Profundidade de Captura (10-bit HLG)*, *Precisão Interna (16-bit Float)* e *Exportação (10-bit HEVC)* — sem prometer recuperação de informação descartada pelo ISP original.

---

## 3. Limitações Reais de Hardware e Soluções Transparentes

- **ProRes RAW Interno:** o framework público `AVFoundation` do iOS não disponibiliza gravação de vídeo **ProRes RAW** diretamente no iPhone sem gravador externo dedicado. O Câmera Pro informa claramente essa limitação na tela *Pro & Hardware* e disponibiliza **12-bit Apple ProRAW DNG** para fotografia, além de **10-bit Apple Log / `CPLog10`** com **Sidecar Não Destrutivo `.cpsidecar.json`** para vídeo.
- **Liquid Glass (iOS 26 vs iOS 17–18):** no iOS 26+, [`cpAdaptiveGlass`](file:///home/antigravity/Gssgabi/CameraPro/Packages/CameraProCore/Sources/CPDesignSystem/AdaptiveLiquidGlass.swift) utiliza `.glassEffect(...)` nativo protegido por `#if compiler(>=6.2) && canImport(FoundationModels)`. Em iOS 17 e iOS 18, renderiza automaticamente o equivalente visual translúcido com `.ultraThinMaterial` e borda especular cromática sem perda funcional.
- **Profundidade Computacional em Lentes sem LiDAR:** quando a lente ativa (ex.: Ultra-Wide no iPhone 12 Pro) ou aparelho não entrega `AVDepthData` real, o aplicativo usa segmentação Vision (`VNGenerateForegroundInstanceMaskRequest`) + estimativa de profundidade computacional claramente rotulada como *Processamento Computacional*.
