# nurtricenter-sistema-mod-6 — sistema Nur-tricenter

Repositorio de sistema: documentación transversal, compose del sistema completo, `.env` único y pruebas de punta
a punta. Seis microservicios y un API Gateway integrados por RabbitMQ, cada uno en su propio repositorio `*-mod-6`
(separados del monorepo `api-integracion` del Módulo 5, con su historial). Se clonan todos como carpetas hermanas
de esta. Cada repositorio de servicio es autosuficiente: tiene su propio `CLAUDE.md` (reglas comunes y propias) y su propio `.claude/` (hooks, skills
y agentes). Al trabajar dentro de un servicio, mandan su `CLAUDE.md` y su `.claude/`.

## Fuentes de verdad del sistema

| Archivo | Qué es | Manda sobre |
|---|---|---|
| `Defensa_Final_Modulo_5.txt` | Requerimientos R1–R6 | todo |
| `CASO-DE-ESTUDIO.md` | El negocio (transcripción del caso) | todo lo de negocio |
| `REGLAS-MINIMAS.md` | Reglas comunes G, A, D, M, S, H, K y catálogo de errores D2.1 | la documentación de cada servicio |
| `ESTADO-IMPLEMENTACION.md` §5 | Catálogo de eventos de integración | lo transversal de cada `DESIGN.md` |
| `ARQUITECTURA.md` | Vista integrada: servicios, gateway, Consul, RabbitMQ, flujos y despliegue | — (resume) |
| `../<repo>/docs/DESIGN.md` | El interior de cada servicio (21 secciones) | el código de ese servicio |

- **Lo transversal se decide aquí.** Un contrato de integración o una regla común cambia primero en
  `REGLAS-MINIMAS.md` o en el catálogo, después en el productor y por último en los consumidores (G2), y se
  copia al `CLAUDE.md` de cada servicio afectado.
- **El código es la verdad cuando un documento lo contradice (G3).** Se corrige uno de los dos.
- **Incoherencias:** todas, de cualquier servicio o del gateway, se registran en el `INCOHERENCIAS.md` global
  de la raíz de este repositorio (`INC-<n> · <servicio> · <título>`, numeración única), que crea la skill `/incoherencia` de cada
  servicio con la primera. Solo el usuario las resuelve.

## Mapa de repositorios

| Servicio | Repositorio (carpeta hermana) | BC | Stack | Puerto host |
|---|---|---|---|---|
| API Gateway | `../ms-api-gateway-mod-6` | — | .NET 8, YARP, Consul, JWT | 5000 |
| Pacientes y evaluación | `../ms-pacientes-evaluacion-mod-6` | BC1 | .NET 8, EF 8, MediatR 12.5.0 | 5144 |
| Plan nutricional | `../ms-plan-nutricional-mod-6` | BC2 | Python 3.12, FastAPI, SQLAlchemy async, aio-pika, uv | 8010 |
| Contratos y facturación | `../ms-contratos-facturacion-mod-6` | BC3 | .NET 10, EF 10, MediatR 12.5.0, Joseco.DDD.Core | 5030 |
| Catering (calendario de entrega) | `../ms-catering-mod-6` | BC4 | Python 3.12, FastAPI, SQLAlchemy async, aio-pika, uv | 8020 |
| Producción de alimentos | `../ms-produccion-alimentos-mod-6` | BC5 | .NET 8, EF 8, MediatR 12.5.0 | 5234 |
| Logística de entrega | `../ms-logistica-entrega-mod-6` | BC6 | .NET 10, EF 10, MediatR 12.5.0, Joseco.DDD.Core | 5060 |

La numeración BC1–BC6 es la del sistema (K1).

Sistema completo: `docker-compose.sistema.yml` de este repositorio, por imágenes de GHCR (`ghcr.io/nurtricenter-sistema-mod-6/<repo>:<tag>`),
generado con `herramientas/unir_compose.py` desde el compose de cada repositorio; se regenera cuando cambia uno.
Solo infraestructura para desarrollo: `../ms-api-gateway-mod-6/docker-compose.yml` (Consul, RabbitMQ y gateway, red
`nurtricenter_net`). Secretos: `pwsh -File scripts/generar-env.ps1` escribe el `.env` único. Prueba de punta a punta:
`powershell -ExecutionPolicy Bypass -File pruebas/flujo-e2e.ps1` en Windows, o
`pwsh -File pruebas/flujo-e2e.ps1` en macOS y Linux (PowerShell 7).

## Cómo trabajamos

- **Plan antes de código.** Todo cambio no trivial se propone como plan concreto y espera la aprobación del usuario.
- **Test primero:** RED observado, implementación, GREEN.
- **La documentación se actualiza con el código:** `DESIGN.md` del servicio, y en la raíz el catálogo,
  `REGLAS-MINIMAS.md` y `ARQUITECTURA.md` cuando el cambio es transversal.
- **Commits** solo cuando el usuario los pide: Conventional Commits en español, imperativo, sin punto final y sin
  atribución de IA. Nunca `push`, `reset --hard`, `migrations remove` ni borrados de datos o volúmenes.
- **Al cerrar un bloque:** build y suite completa del servicio, informando el resultado real.
