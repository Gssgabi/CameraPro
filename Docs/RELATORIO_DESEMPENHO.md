# Relatório de Desempenho e Engenharia de Memória — Câmera Pro

## 1. Pipeline End-to-End em Alta Precisão (16-bit / 32-bit Float)
- **Zero Conversões Intermediárias para 8 bits:** todas as entradas biplanares 8-bit e 10-bit (`kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange`) são convertidas diretamente para texturas Metal `.rgba16Float` (ou `.rgba32Float` no modo Mastering em dispositivos compatíveis com `supports32BitFloatFiltering`) logo no primeiro kernel [`cpDecodeYCbCrBiplanarToLinear`](file:///home/antigravity/Gssgabi/CameraPro/CameraPro/Shaders/ColorSpaceAndLog.metal).
- **Reuso de Buffers (`MetalTexturePool`):** o pool em [`MetalRenderEngine.swift`](file:///home/antigravity/Gssgabi/CameraPro/Packages/CameraProCore/Sources/CPMetalPipeline/MetalRenderEngine.swift) mantém até 6 texturas pré-alocadas por resolução/formato, eliminando alocações contínuas por quadro a 60 fps e reduzindo picos de memória durante gravações prolongadas.

## 2. Carregamento Sob Demanda de 1.124 LUTs (`CameraProLUTs.lutpack`)
- **Mapeamento Zero-Copy (`mappedIfSafe`):** embora o catálogo inclua **1.124 LUTs** (`36,57 MB` em formato IEEE-754 Float16 binário), o aplicativo **não** carrega a tabela completa na RAM no boot.
- Cada LUT criativa (`17³ × 3 × 2 bytes = 29,4 KB`) ou técnica (`33³ × 3 × 2 bytes = 215,6 KB`) é lida sob demanda por offset exato e mantida em um cache **LRU limitado a 32 texturas 3D Metal** (~3–6 MB totais em VRAM/memória compartilhada), mantendo o consumo basal baixíssimo mesmo no iPhone XS / iPhone 12 Pro.

## 3. Governança Térmica e Controle de Perda de Quadros
- O método `recommendedPreviewScale` monitora continuamente `ProcessInfo.processInfo.thermalState`:
  - `.nominal` → `1.0x` (resolução total na prévia)
  - `.fair` → `0.85x`
  - `.serious` → `0.65x`
  - `.critical` → `0.50x`
- **Garantia de Integridade:** a redução adaptativa afeta **exclusivamente** a prévia do visor e scopes em tempo real — a gravação original e a precisão do arquivo salvo jamais são degradadas silenciosamente.

## 4. Fluxo Proxy e Processamento Assíncrono
- Operações pesadas (super-resolução multi-quadro, interpolação RIFE, reconstrução piramidal de objetos e renderização de timelines 4K múltiplas) executam em filas assíncronas e suportam geração de proxies `960×540` via [`ProxyMediaGenerator`](file:///home/antigravity/Gssgabi/CameraPro/Packages/CameraProCore/Sources/CPEditor/EditorProjectModel.swift), preservando responsividade da UI e exportando na mídia original em resolução máxima.
