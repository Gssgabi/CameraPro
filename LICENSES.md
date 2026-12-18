# Licenças e Conformidade — Câmera Pro

A distribuição combinada do aplicativo **Câmera Pro** é licenciada sob **GNU General Public License v3.0 or later (`GPL-3.0-or-later`)**, garantindo compatibilidade integral com todos os componentes abertos incorporados e respeitando integralmente todas as licenças individuais de origem.

## 1. Compatibilidade de Licenças

| Licença de Origem | Projetos / Recursos Incorporados ou Adaptados | Obrigações Cumpridas |
| :--- | :--- | :--- |
| **GPL-3.0 / GPL-3.0-or-later** | `TareqAmeer/Chroma-App` (Chromasmith looks), `gyroflow/gyroflow` (quatérnios/RS), `darktable-org/darktable`, `jcelaya/hdrmerge`, `mvimercati/xmp2cube`, `andreavolpato/spektrafilm` | Código-fonte aberto mantido sob GPL-3.0-or-later com avisos intactos |
| **CC-BY-SA-4.0** | `Norton0924/OpenSourceLuts` (Spektrafilm + RawTherapee Film Simulations) | Atribuição mantida, alterações documentadas; compatível unilateralmente com GPLv3 |
| **CC-BY-4.0** | `slaycamera/luts` (`slay-01-amber` .. `slay-05-portrait`) | Atribuição preservada no catálogo e na tela Créditos & Licenças |
| **LGPL-3.0** | `lensfun/lensfun` (equações Brown-Conrady / TCA) | Modelo matemático e atribuição preservados |
| **MPL-2.0** | `Vanilagy/mediabunny` (referência de arquitetura de containers) | Compatível com GPLv3 |
| **Apache-2.0** | `AndreFrelicot/paper-shaders-swift`, `erik-sutton95/OpenPocketCine`, `atelier-socle/swift-capture-kit`, `quantumnoblesix/SwiftMediaEditor`, `AcademySoftwareFoundation/OpenTimelineIO`, `google/hdrnet`, `Wenhao-Li-777/FastLLVE`, `opencv/opencv`, `cinemore/rife-metal`, `ckkelvinchan/BasicVSR_PlusPlus`, `advimman/lama`, `facebookresearch/segment-anything`, `facebookresearch/sam2`, `security-union/remote-shutter`, `ChenyangLEI/All-In-One-Deflicker` | Avisos de copyright Apache-2.0 preservados |
| **MIT** | `didisouzacosta/VideoEditorKit`, `Day1Labs/YOYO-Camera`, `Luminoid/Prism`, `NextLevel/NextLevel`, `Eabusham2/HorizonCamera`, `YahiaAngelo/Film-Camera-IOS`, `YahiaAngelo/Film-Luts`, `peva3/EmulsionPresets`, `yangKJ/Harbeth`, `Silence-GitHub/BBMetalImage`, `InsaneArts/shaderskit`, `heestand-xyz/PixelKit`, `Aemi-Studio/AemiSDR`, `mrdoob/three.js`, `ronan18/SwiftCube`, `JanLohse/spectral_film_lut`, `dd7200/lutmator`, `sadziu/Fuji-Recipe-Converter`, `tuxi/TimelineKit`, `chriskonstad/LightEditor`, `asterd/autotone`, `zkawfanx/StableLLVE`, `cinemore/fsr-metal`, `swz30/Restormer`, `hzwer/ECCV2022-RIFE`, `PetteriAimonen/focus-stack`, `ggml-org/whisper.cpp`, `Timac/SunCalc`, `orchetect/swift-timecode`, `AudioKit/AudioKit`, `CastorLogic/SignalKit`, `lelanddutcher/open-prompter`, `f/textream`, `aiwithenoch/reebopensource`, `adro0303/ipa-builder`, `gsurma/metal_camera`, `michaelsboost/CamDesk`, `Roenbaeck/tubeist`, `jason0x24/CoFrame`, `mrsathyasankar/dualcam-studio`, `TryAILab/DualCamBlackout`, `MetalPetal/MetalPetal`, `letbakty/MetalForge`, `aldealabs/raster` | Avisos de copyright e permissão MIT preservados |
| **BSD-3-Clause** | `xiph/rnnoise` (`COPYING` incluso em `CPRNNoiseC/LICENSE_RNNOISE.txt`), `BradLarson/GPUImage3`, `AcademySoftwareFoundation/OpenColorIO`, `AcademySoftwareFoundation/OpenColorIO-Config-ACES`, `xinntao/Real-ESRGAN`, `Breakthrough/PySceneDetect`, `HaishinKit/HaishinKit.swift` | Avisos BSD-3 preservados |
| **Zlib / Unlicense** | `pmndrs/postprocessing` (`Zlib`), `WyattBlue/auto-editor` (`Unlicense`) | Avisos preservados |

## 2. Repositórios Auditados e NÃO Incorporados (Reimplementação Limpa)

Os projetos abaixo foram auditados individualmente e tiveram seu código ou pesos **excluídos** por ausência de licença aberta, termos não comerciais ou licença comercial proprietária, sendo substituídos por implementações próprias limpas com APIs nativas da Apple e importação manual de arquivos pelo usuário:

- `IgnacioPro/iphone-raw`, `Shreeyak/cambrian-ios-camera`, `cyberhirsch/LUTr`, `chrisperkles/LightroomPresetsToLUTS`, `LivDevGit/GradeStudio`, `tandinhlee/stabvideo`, `binnyva/second-shooter`, `laanlabs/VoicePrompter` (sem licença aberta explícita).
- `apyfz/lutty-ios` (PolyForm Noncommercial 1.0.0), `chenweisomebody126/SegmentKit` (Licença comercial proprietária), `JingyunLiang/VRT` (CC-BY-NC-4.0), `sczhou/ProPainter` (NTU S-Lab Non-Commercial 1.0), `marxo126/CuePrompt` (Non-Commercial).
- **Panasonic Lumix V-Log / VariCam LUTs**: redistribuição não autorizada pelo site da Panasonic — implementadas equações públicas do whitepaper V-Log/V-Gamut + importador manual de `.cube`/`.vlt` pelo usuário.
