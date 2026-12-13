# Arquitectura del sistema Nur-tricenter

Arquitectura del sistema integrado: un API Gateway, Consul, RabbitMQ y seis microservicios. Describe el sistema **como está implementado** (el código es la verdad, G3). Las rutas son relativas a la raíz del repositorio.

## Índice

1. [Propósito, alcance y jerarquía documental](#1-propósito-alcance-y-jerarquía-documental)
2. [Requerimientos de la defensa](#2-requerimientos-de-la-defensa)
3. [Contexto y bounded contexts](#3-contexto-y-bounded-contexts)
4. [Vista de componentes](#4-vista-de-componentes)
5. [Comunicación entre servicios](#5-comunicación-entre-servicios)
6. [Catálogo de eventos](#6-catálogo-de-eventos)
7. [Flujos principales](#7-flujos-principales)
8. [Seguridad de punta a punta](#8-seguridad-de-punta-a-punta)
9. [Descubrimiento y salud](#9-descubrimiento-y-salud)
10. [Datos](#10-datos)
11. [Despliegue y ejecución](#11-despliegue-y-ejecución)
12. [Decisiones transversales y desviaciones conocidas](#12-decisiones-transversales-y-desviaciones-conocidas)
13. [Índice de documentos](#13-índice-de-documentos)

## 1. Propósito, alcance y jerarquía documental

Cubre lo transversal: topología, mensajería, seguridad, descubrimiento, datos y despliegue. El interior de cada servicio está en su `docs/DESIGN.md`, y la lista de campos de cada evento en el catálogo.

**Jerarquía documental:**

| Archivo | Qué es | Manda sobre |
|---|---|---|
| `Defensa_Final_Modulo_5.txt` | Requerimientos R1–R6 | todo |
| `CASO-DE-ESTUDIO.md` | El negocio | todo lo de negocio |
| `REGLAS-MINIMAS.md` | Reglas comunes (G, A, D, M, S, H, K) | la documentación de cada servicio |
| `ESTADO-IMPLEMENTACION.md` §5 | Catálogo de eventos de integración | lo transversal de los documentos de servicio |
| `<servicio>/docs/DESIGN.md` | El interior de cada servicio | el código de ese servicio |
| `ARQUITECTURA.md` (este) | Vista integrada | — (resume; no redefine contratos) |

Un contrato transversal cambia primero en `REGLAS-MINIMAS.md` o en el catálogo, luego en el productor y por último en los consumidores (G2). Cuando un documento contradice al código se corrige uno de los dos (G3); las contradicciones de todos los servicios se registran en el `INCOHERENCIAS.md` global de la raíz del monorepo, que se crea con la primera.

## 2. Requerimientos de la defensa

Fuente: `Defensa_Final_Modulo_5.txt`. R1–R6 se cumplen.

| Id | Requerimiento | Cómo lo cubre la arquitectura | Sección |
|---|---|---|---|
| R1 | API Gateway para comunicar los microservicios al exterior | `ms-api-gateway` (.NET 8, YARP) es la única entrada pública; rutas fijas `/<prefijo>/**` | [4](#4-vista-de-componentes), [8](#8-seguridad-de-punta-a-punta) |
| R2 | Service Discovery para registro y descubrimiento | Consul: cada servicio se registra con su nombre y un check a `/health`; el gateway resuelve destinos sanos | [9](#9-descubrimiento-y-salud) |
| R3 | Integración de los microservicios del diplomado | Seis servicios de tres equipos, integrados por eventos y levantados con `docker-compose.sistema.yml` | [3](#3-contexto-y-bounded-contexts), [7](#7-flujos-principales), [11](#11-despliegue-y-ejecución) |
| R4 | Seguridad en los endpoints | JWT HS256 emitido por el gateway, matriz de roles por ruta y método, revalidación y pertenencia en cada servicio | [8](#8-seguridad-de-punta-a-punta) |
| R5 | Patrón Transactional Outbox | Outbox en la misma transacción que el agregado, en los seis servicios, con relay y publisher confirms | [5](#5-comunicación-entre-servicios) |
| R6 | Comunicación interna asíncrona por broker (salvo motivo aceptable) | RabbitMQ, exchange `nurtricenter.events`; ningún servicio llama a otro por HTTP en ejecución | [5](#5-comunicación-entre-servicios), [6](#6-catálogo-de-eventos) |

## 3. Contexto y bounded contexts

Numeración BC1–BC6 del sistema (K1).

| BC | Servicio | Responsabilidad | Equipo (carpeta) |
|---|---|---|---|
| BC1 | `ms-pacientes-evaluacion` | Pacientes, consulta inicial, evaluaciones de seguimiento y evolución de mediciones | `katering/` |
| BC2 | `ms-plan-nutricional` | Planes nutricionales, plantillas y catálogo de recetas; asesoramiento habilitado | `luis/` |
| BC3 | `ms-contratos-facturacion` | Contratos, facturación, controles adicionales y saga de contratación de catering | `elvis/` |
| BC4 | `ms-catering` | Calendario de entrega, direcciones, días sin entrega y corte D-1 | `luis/` |
| BC5 | `ms-produccion-alimentos` | Órdenes de producción, porciones y paquetes con etiqueta | `katering/` |
| BC6 | `ms-logistica-entrega` | Rutas con geolocalización, constancias de entrega e incidencias; evidencias | `elvis/` |

### 3.1 Mapa de contexto

Las flechas son eventos (sentido productor → consumidor). Ninguna es una llamada HTTP.

```mermaid
flowchart LR
    BC1["BC1 Pacientes<br/>y Evaluación"]
    BC2["BC2 Plan<br/>nutricional"]
    BC3["BC3 Contratos<br/>y Facturación"]
    BC4["BC4 Catering"]
    BC5["BC5 Producción"]
    BC6["BC6 Logística"]
    BC1 -->|"paciente.registrado<br/>evaluacion.registrada"| BC3
    BC2 -->|"plan_nutricional.creado"| BC3
    BC2 -->|"plan_nutricional.creado / finalizado / cancelado"| BC4
    BC2 -->|"plan_nutricional.actualizado"| BC5
    BC3 -->|"servicio.contratado<br/>contrato.cancelado / completado"| BC4
    BC3 -->|"servicio.contratado (ASESORAMIENTO)<br/>contrato.cancelado"| BC2
    BC3 -->|"servicio.contratado<br/>contrato.anulado"| BC5
    BC4 -->|"calendario.creado / rechazado"| BC3
    BC4 -->|"entregas_del_dia.confirmadas<br/>calendario.creado<br/>direccion_entrega.cambiada"| BC5
    BC4 -->|"calendario.cancelado"| BC6
    BC5 -->|"paquetes.listos"| BC6
    BC6 -->|"incidencia_entrega.registrada<br/>(PAQUETE_DANADO)"| BC4
    BC6 -->|"entrega.confirmada<br/>incidencia_entrega.registrada"| BC1
```

Relaciones de contexto: BC5 es conformista con los payloads de BC2, BC3 y BC4 y mantiene réplicas locales (event-carried state transfer); BC3 orquesta la saga de catering con BC4 (sección 7.1).

### 3.2 Dueño de cada regla del caso de estudio (`REGLAS-MINIMAS.md` §2.1, D4)

| Regla del caso | BC dueño | Cómo la conocen los demás |
|---|---|---|
| Duración del plan: 15 o 30 días; el contrato de catering, 15 o 30. El plan de asesoramiento de 15 días no se valida | BC2 (plan) y BC3 (contrato de catering) | `servicio.contratado`, `plan_nutricional.creado` |
| Facturación al contratar | BC3 | `factura.emitida` |
| Controles facturados aparte solo sin catering activo | BC3 | `evaluacion.registrada` (`tipo = "CONTROL"`) |
| Ciclo de vida del calendario: lo gobierna el contrato, no el plan | BC4, que reacciona a `contrato.*` | `calendario.*` |
| Dirección por día, días sin entrega y anticipación de 2 días | BC4 | `direccion_entrega.cambiada`, `dia_sin_entrega.marcado` |
| Producción el día anterior con las entregas confirmadas | BC5, a partir del corte D-1 de BC4 | `entregas_del_dia.confirmadas` → `paquetes.listos` |
| Etiqueta del paquete con datos del paciente, dirección e identificación | BC5 | `paquetes.listos` |
| Rutas con geolocalización y constancia de entrega | BC6 | `ruta.optimizada`, `entrega.confirmada`, `incidencia_entrega.registrada` |
| Evolución de mediciones visible para el paciente | BC1 | endpoint propio (rol `paciente`, claim `paciente_id`) |
| El plan nutricional es el producto de un asesoramiento contratado | BC2 (I-P8), a partir de la réplica `asesoramientos_habilitados` | `servicio.contratado` (ASESORAMIENTO), `contrato.cancelado` |
| Constancia de entrega visible para el paciente | BC1 (historial), a partir de BC6 | `entrega.confirmada`, `incidencia_entrega.registrada` |

## 4. Vista de componentes

```mermaid
flowchart TB
    CLI["Cliente / Postman / pruebas"] -->|"HTTP + JWT"| GW
    subgraph Entrada["Entrada pública"]
        GW["API Gateway<br/>.NET 8 · YARP<br/>login · JWT · matriz de roles · rate limit<br/>:5000"]
    end
    subgraph Infra["Infraestructura"]
        CS[("Consul<br/>:8500")]
        MQ[("RabbitMQ<br/>exchange nurtricenter.events<br/>:5672 / :15672")]
    end
    subgraph Servicios["Microservicios (cada uno con su base)"]
        PAC["BC1 pacientes<br/>.NET 8 · SQL Server"]
        PLA["BC2 plan-nutricional<br/>FastAPI · PostgreSQL"]
        CON["BC3 contratos<br/>.NET 10 · PostgreSQL"]
        CAT["BC4 catering<br/>FastAPI · PostgreSQL"]
        PRO["BC5 produccion<br/>.NET 8 · SQL Server"]
        LOG["BC6 logistica<br/>.NET 10 · PostgreSQL"]
    end
    GW -->|"proxy sin prefijo"| PAC & PLA & CON & CAT & PRO & LOG
    GW -.->|"instancias sanas (consulta bloqueante)"| CS
    PAC & PLA & CON & CAT & PRO & LOG -.->|"registro + /health"| CS
    PAC & PLA & CON & CAT & PRO & LOG <-->|"outbox → publica / cola + inbox"| MQ
    GW -.->|"solo /health"| MQ
```

### 4.1 API Gateway (`../ms-api-gateway-mod-6`)

Detalle en [`../ms-api-gateway-mod-6/docs/DESIGN.md`](../ms-api-gateway-mod-6/docs/DESIGN.md).

| Pieza | Qué hace | Dónde |
|---|---|---|
| Rutas fijas | Una entrada por servicio en `Servicios` genera ruta y cluster YARP; quita el prefijo antes de reenviar | `MsApiGateway/appsettings.json`, `Enrutamiento/ConstructorDeRutas.cs` |
| Descubrimiento | Una consulta bloqueante a Consul por servicio: actualiza los destinos en cuanto cambian las instancias sanas. Health check pasivo de YARP por cluster | `ServiceDiscovery/ActualizadorDeDestinosBackgroundService.cs` |
| Login y JWT | `POST /auth/login` emite un JWT HS256 con el claim `rol` (y `paciente_id` para el rol `paciente`, `repartidor_id` para el rol `repartidor`) | `Program.cs`, `Seguridad/EmisorDeTokens.cs` |
| Matriz de roles | Una fila `{ruta, métodos, roles}` por ruta; 401 sin token y 403 con otro rol antes de llegar al servicio; el comodín de cada prefijo solo admite `admin`, así que a otro rol un path o un método no declarado bajo un prefijo le responde 403, no 404 ni 405 (D2) | `MsApiGateway/matriz-roles.json` |
| Correlación (H3) | Primero del pipeline: acepta `X-Correlation-Id` válido o genera uno, lo reenvía al servicio y lo devuelve en toda respuesta | `Correlacion/CorrelacionMiddleware.cs` |
| Límite de tasa | Ventana fija de 1 minuto por IP: `login` 10 y `general` 300 por defecto (el compose sube `login` a 60 con `LIMITE_LOGIN_POR_MINUTO`); 429 al excederse. Corre antes de la autenticación, así una ráfaga sin token también cuenta | `Program.cs` (`AddRateLimiter`, `UseRateLimiter`) |
| Endpoints propios | `GET /` (informativo), `GET /health` (H2), `POST /auth/login`, `PUT /auth/usuarios/{usuario}/paciente` (vincula el usuario con un paciente de BC1) y `PUT /auth/usuarios/{usuario}/repartidor` (lo vincula con un repartidor de BC6); los dos vínculos, solo `admin` | `Program.cs` |
| Autenticación por defecto (S8) | `FallbackPolicy` autenticada; solo `/`, `/health` y `/auth/login` son anónimos | `Program.cs` |
| Errores propios | Cuerpo `{codigo, mensaje}` del catálogo D2.1; los errores que traen cuerpo desde un servicio se reenvían intactos | `Errores/RespuestasDeError.cs` |

### 4.2 Los seis servicios

| BC | Servicio | Stack | Puerto host | Base de datos (puerto host) | Nombre en Consul | Prefijo en el gateway |
|---|---|---|---|---|---|---|
| BC1 | `../ms-pacientes-evaluacion-mod-6` | .NET 8, EF Core 8, MediatR | 5144 | SQL Server 2022 (1433) | `pacientes` | `/pacientes` |
| BC2 | `../ms-plan-nutricional-mod-6` | Python 3.12, FastAPI, SQLAlchemy async, aio-pika | 8010 | PostgreSQL 15 (5434) | `ms-plan-nutricional` | `/plan-nutricional` |
| BC3 | `../ms-contratos-facturacion-mod-6` | .NET 10, EF 10, MediatR 12.5.0, Joseco.DDD.Core | 5030 | PostgreSQL 16 (5435) | `ms-contratos` | `/contratos` |
| BC4 | `../ms-catering-mod-6` | Python 3.12, FastAPI, SQLAlchemy async, aio-pika | 8020 | PostgreSQL 15 (5433) | `ms-catering` | `/catering` |
| BC5 | `../ms-produccion-alimentos-mod-6` | .NET 8, EF Core 8, MediatR | 5234 | SQL Server 2022 (1434) | `produccion` | `/produccion` |
| BC6 | `../ms-logistica-entrega-mod-6` | .NET 10, EF 10, MediatR 12.5.0, Joseco.DDD.Core | 5060 | PostgreSQL 16 (5436) | `ms-logistica` | `/logistica` |

Fuentes: `../ms-api-gateway-mod-6/MsApiGateway/appsettings.json` y los `docker-compose.yml` de cada servicio. Los puertos directos sirven para depurar: sin un JWT válido responden 401 (S2).

Estructura común: arquitectura limpia (Presentación → Application → Domain, Infrastructure implementa los puertos; A1) con modelo de dominio rico y un agregado por transacción (D1, D3). Los servicios .NET separan `Domain`, `Application`, `Infrastructure` y `Api`/`WebApi`; los Python, `domain`, `application`, `infrastructure` y `presentation`. Las consultas que necesitan el ORM viven en `Infrastructure` (A2).

### 4.3 Ficha de cada servicio

Lo esencial del interior de cada servicio; el detalle (invariantes, errores, tablas) está en su `docs/DESIGN.md`.
Los roles de cada endpoint están en `../ms-api-gateway-mod-6/MsApiGateway/matriz-roles.json` y en el §11 de cada DESIGN.

| BC | Agregados | Reglas y comportamientos destacados | Estado que recibe por eventos |
|---|---|---|---|
| BC1 pacientes | `Paciente` (con `ConsultaInicial`, `EvaluacionSeguimiento`, `Anamnesis`) | Evaluar exige paciente activo (409 `PACIENTE_INACTIVO`) y consulta inicial previa (409 `CONSULTA_INICIAL_REQUERIDA`); el paciente solo ve lo suyo (S4) | Read model `HistorialEntregas` (una fila por parada) desde `entrega.confirmada` e `incidencia_entrega.registrada`; un paciente desconocido va a la DLQ |
| BC2 plan nutricional | `PlanNutricional` (con `PlanDia`, `TiempoComida`, `Receta`), `RecetaCatalogo`, `PlantillaPlan` | Duración 15 o 30 días, con los días 1..N fijos; `ACTIVO → FINALIZADO \| CANCELADO`; recetas copiadas del catálogo (K5); crear un plan exige un asesoramiento activo (I-P8, 400 `ASESORAMIENTO_NO_HABILITADO`) | Réplica `asesoramientos_habilitados` desde `servicio.contratado` (ASESORAMIENTO) y `contrato.cancelado` (la cancelación es terminal) |
| BC3 contratos | `Contrato`, `Factura`, `ControlAdicional`, `ServicioCatalogo` | Precio congelado al contratar; catering de 15 o 30 días; saga de catering (§7.1) con TIMEOUT y token `xmin`; controles facturados solo sin catering activo; `contrato.completado` por un proceso diario | Réplicas de pacientes y planes; respuestas de la saga |
| BC4 catering | `CalendarioEntrega` (con `Entrega`, `DireccionHabitual`) | Regla de 2 días de anticipación, también para cancelar (cancela desde hoy + 2); 15 o 30 días; un calendario activo por paciente; el calendario de un contrato nace con la dirección pendiente; corte D-1 diario | Contratos, planes vigentes, reposición por `PAQUETE_DANADO` |
| BC5 producción | `OrdenProduccion` (con `ItemOrden`), `Paquete` (con `Porcion`) | El corte D-1 genera la orden (`Origen = CORTE`, una por fecha) y un paquete por entrega; sin contrato o datos en la réplica, 409 `CONTRATO_PENDIENTE`, `DIRECCION_PENDIENTE` o `DATOS_PACIENTE_PENDIENTES` y no publica (D6) | Réplicas de contratos de catering, calendarios, direcciones y planes (plan → día → recetas) |
| BC6 logística | `RutaEntrega` (con `ParadaEntrega`), `Repartidor` | Invariantes I1–I15; constancia obligatoria (I5); capacidad del repartidor; el repartidor solo opera sus rutas (`repartidor_id`, S4); evidencias en PostgreSQL | Paquetes por asignar desde `paquetes.listos`; paradas retiradas por `calendario.cancelado` |

## 5. Comunicación entre servicios

### 5.1 Regla A4 y excepciones aceptadas

**Sin HTTP síncrono entre servicios (A4).** La única comunicación HTTP de negocio es cliente → gateway → servicio; los datos de otro servicio llegan por eventos y se guardan como réplicas locales (sección 10). Los únicos clientes HTTP del código de producción son de infraestructura:

| Cliente | Para qué |
|---|---|
| YARP del gateway | Reenvío de las peticiones externas (S1) |
| Cliente de Consul (.NET, gateway y `httpx` en los Python) | Registro, baja y descubrimiento |
| `/health` del gateway abre una conexión a RabbitMQ | Solo comprobación de salud, no es comunicación de negocio |

### 5.2 Topología RabbitMQ (M1–M3)

```mermaid
flowchart LR
    P["Productores<br/>(relay del outbox)"] -->|"routing key<br/>entidad.participio"| EX{{"exchange topic durable<br/>nurtricenter.events"}}
    EX --> Q1["ms-pacientes.eventos"]
    EX --> Q2["ms-plan-nutricional.eventos"]
    EX --> Q3["ms-contratos.eventos"]
    EX --> Q4["ms-catering.eventos"]
    EX --> Q5["ms-produccion.eventos"]
    EX --> Q6["ms-logistica.eventos"]
    Q1 & Q2 & Q3 & Q4 & Q5 & Q6 -->|"nack sin reencolar"| DLX{{"exchange direct<br/>nurtricenter.events.dlx"}}
    DLX --> D["cola &lt;servicio&gt;.eventos.dlq<br/>(una por consumidor)"]
```

| Elemento | Valor | Regla |
|---|---|---|
| Exchange | `nurtricenter.events`, topic, durable | M1 |
| Routing keys | `<entidad>.<participio>` en snake_case (`contrato.cancelado`) | M1 |
| Colas | Una durable por servicio: `ms-pacientes.eventos`, `ms-plan-nutricional.eventos`, `ms-contratos.eventos`, `ms-catering.eventos`, `ms-produccion.eventos`, `ms-logistica.eventos` | M1 |
| DLX | `nurtricenter.events.dlx` (direct, durable); la cola principal declara `x-dead-letter-exchange` y `x-dead-letter-routing-key` | M2 |
| DLQ | `<cola>.dlq`, enlazada con la routing key `<cola>`; seis en total | M2 |
| Reintento | Un fallo transitorio se reintenta **una vez** (espera de 1 s y reencolado); si ya venía reentregado va a la DLQ | M3 |
| Contrato incumplido | JSON ilegible, payload que no es objeto, campo obligatorio ausente, routing key sin manejador o error de dominio van **directo** a la DLQ | M3 |
| Prefetch | 10 mensajes por consumidor | — |
| Reconexión | El consumidor reintenta cada 5 s; los publicadores descartan el canal roto y reconectan | — |

Fuentes: sección «Integración del Módulo 5» (§21) del `docs/DESIGN.md` de cada servicio.

### 5.3 Outbox (M4) e Inbox (M5)

```mermaid
sequenceDiagram
    participant H as Caso de uso
    participant DB as Base del productor
    participant R as Relay del outbox
    participant MQ as RabbitMQ
    participant K as Consumidor
    participant DB2 as Base del consumidor
    H->>DB: una transacción: agregado + fila de outbox
    loop cada 2 s (Python) o 3 s (.NET)
        R->>DB: una transacción: filas pendientes en orden, con bloqueo que salta las bloqueadas
        R->>MQ: publish persistente con message_id = Id de la fila + confirm
        R->>DB: marca la fila como publicada (o suma un intento; al décimo, fallido_en) y commit
    end
    MQ->>K: entrega al menos una vez
    K->>DB2: una transacción: efecto + fila de inbox (message_id)
    alt duplicado
        K->>MQ: ack, sin efecto
    else nuevo
        K->>MQ: ack
    end
```

| Servicio | Tabla de outbox | Relay | Inbox | Cómo escribe el outbox |
|---|---|---|---|---|
| BC1 pacientes | `OutboxMessages` | `ProcesadorOutbox` (cada 3 s, lote de 20, `UPDLOCK, READPAST`) | `EventosProcesados` | `EfOutboxWriter` en el mismo `DbContext` y `SaveChanges` que el agregado |
| BC2 plan-nutricional | `outbox` | `OutboxRelay` (cada 2 s, lote de 50, `FOR UPDATE SKIP LOCKED`) | `eventos_procesados` | `guardar()` del repositorio, misma sesión |
| BC3 contratos | `outbox_messages` | `ProcesadorOutbox` (cada 3 s, lote de 20, `FOR UPDATE SKIP LOCKED`) | `eventos_procesados` | `OutboxIntegrationEventPublisher` dentro de `UnitOfWork.CommitAsync`, antes de `SaveChanges` |
| BC4 catering | `outbox` | `OutboxRelay` (cada 2 s, lote de 50, `FOR UPDATE SKIP LOCKED`) | `eventos_procesados` | `guardar()` y los registros de saga y corte, misma sesión |
| BC5 produccion | `OutboxMessages` | `ProcesadorOutbox` (cada 3 s, lote de 20, `UPDLOCK, READPAST`) | `EventosProcesados` | `EfOutboxWriter`, mismo `SaveChanges` |
| BC6 logistica | `outbox_messages` | `ProcesadorOutbox` (cada 3 s, lote de 20, `FOR UPDATE SKIP LOCKED`) | `eventos_procesados` | `OutboxIntegrationEventPublisher` en `UnitOfWork.CommitAsync` |

- Si RabbitMQ está caído, la fila queda pendiente y se publica al volver: ningún evento se pierde ni se publica sin su cambio guardado. La caída no cuenta intentos.
- **Una réplica por fila.** El relay lee y marca dentro de una transacción con un bloqueo de fila que salta las bloqueadas: con varias instancias del mismo servicio, cada fila la publica una sola.
- **Tope de intentos.** Si una fila falla con el broker disponible (payload inválido, `nack`), suma un intento y corta el lote para conservar el orden. Al décimo intento se marca `fallido_en` y deja de bloquear a las siguientes; queda en la tabla para revisarla a mano. En los seis servicios: `Intentos`/`intentos`, `UltimoError`/`ultimo_error` y `FallidoEn`/`fallido_en`, con el índice de pendientes sobre las filas con `procesado_en`/`publicado_en` y `fallido_en` nulos.
- El inbox y el efecto del manejador se guardan en **una sola transacción** (M5); además los manejadores son idempotentes (M6). En los Python, solo el choque con la clave primaria del inbox cuenta como «ya procesado».
- Sin `message_id` AMQP, los consumidores usan el hash SHA-256 de la routing key y el cuerpo (BC2, BC4, BC5).

### 5.4 Nombres y serialización (M7)

Cada evento conserva el estilo de su productor: los .NET publican en **camelCase** y los Python en **snake_case**; los consumidores toleran ambos. Ids como UUID en texto, fechas de negocio `YYYY-MM-DD` (los instantes de auditoría, como `fechaRegistro` de `paciente.registrado`, `fechaConfirmacion` de `contrato.confirmado`, `fechaAnulacion` de `contrato.anulado` y `fechaCancelacion` de `orden.cancelada`, viajan como timestamp ISO 8601), importes como texto y coordenadas como número JSON. Las respuestas HTTP sí son camelCase en todos los servicios (A5). Unificar el estilo de los payloads queda fuera de alcance (`REGLAS-MINIMAS.md` §7).

### 5.5 Correlación (H3)

Un id sigue a cada operación por HTTP y por RabbitMQ (`REGLAS-MINIMAS.md` H3):

```mermaid
sequenceDiagram
    participant C as Cliente
    participant GW as Gateway
    participant P as Productor
    participant MQ as RabbitMQ
    participant K as Consumidor
    C->>GW: X-Correlation-Id: X (o nada / inválido → GUID)
    GW->>P: reenvía X-Correlation-Id: X
    P->>P: contexto X → fila de outbox con correlation_id = X
    P-->>C: respuesta con X-Correlation-Id: X
    P->>MQ: relay: propiedad AMQP correlation_id = X
    MQ->>K: mensaje con correlation_id = X
    K->>K: contexto X → sus eventos salen con correlation_id = X
```

- Formato `^[A-Za-z0-9._-]{1,64}$`; uno ausente o inválido se reemplaza, nunca se rechaza.
- Columna `correlation_id` (64, nullable) en el outbox de los seis servicios; una fila anterior a H3 sale con su `message_id`.
- Un consumidor sin `correlation_id` válido usa el `message_id`; un job programado (TIMEOUT de contratos, corte D-1 de catering) abre uno nuevo por ejecución.
- Logs: scope `CorrelationId` en .NET (`Logging:Console:FormatterName: simple` e `IncludeScopes`; sin `FormatterName`, .NET ignora las `FormatterOptions`) y `[%(correlation_id)s]` en Python.

## 6. Catálogo de eventos

El catálogo completo, con productores, consumidores y campos, vive en
[`ESTADO-IMPLEMENTACION.md`](ESTADO-IMPLEMENTACION.md) §5 (y §5.1 para la saga y el corte D-1); el mapa de
quién publica a quién es el de la sección [3.1](#31-mapa-de-contexto). Todo evento tiene un consumidor con
efecto o está marcado informativo (M8). El gateway no publica ni consume eventos.

## 7. Flujos principales

### 7.1 Alta de paciente, contrato y saga de catering

BC3 orquesta; el contrato de la saga está en `ESTADO-IMPLEMENTACION.md` §5.1. La factura se emite al **confirmar** (sigue siendo «al contratar» del caso), por lo que no hace falta compensar una factura ya emitida. ASESORAMIENTO no pasa por la saga: se confirma y factura de inmediato.

```mermaid
sequenceDiagram
    actor U as Usuario
    participant GW as Gateway
    participant PAC as BC1 pacientes
    participant PLA as BC2 plan
    participant CON as BC3 contratos
    participant CAT as BC4 catering
    participant PRO as BC5 produccion
    U->>GW: registrar paciente
    GW->>PAC: POST /api/pacientes
    PAC-->>U: 200 con el paciente
    PAC--)CON: paciente.registrado (réplica PacienteConocido)
    Note over CON,PLA: contratar ASESORAMIENTO ⇒ servicio.contratado habilita el plan (I-P8)
    PLA--)CON: plan_nutricional.creado (inicio y duración del plan)
    PLA--)CAT: plan_nutricional.creado (plan vigente del paciente)
    U->>GW: contratar CATERING
    GW->>CON: POST /api/contratos
    CON-->>U: 200, contrato PENDIENTE_CONFIRMACION, sin factura
    CON--)CAT: servicio.contratado
    CON--)PRO: servicio.contratado (réplica del contrato)
    alt el calendario se crea
        CAT--)CON: calendario.creado (contrato_id)
        CON->>CON: contrato ACTIVO + factura, un solo commit
        CON--)CON: factura.emitida, contrato.confirmado (informativos)
    else duración inválida, fechas inválidas, solape o contrato ya anulado
        CAT--)CON: calendario.rechazado (motivo_codigo)
        CON->>CON: contrato ANULADO
        CON--)CAT: contrato.anulado (CALENDARIO_RECHAZADO), descarta el calendario si existe
        CON--)PRO: contrato.anulado, borra la réplica del contrato
    end
    Note over CON: Un job anula con TIMEOUT los pendientes sin respuesta (10 min por defecto)
```

Idempotencia: una respuesta sobre un contrato desconocido o que ya no está pendiente no tiene efecto; la carrera entre respuesta y TIMEOUT la resuelve el token de concurrencia `xmin` (`../ms-contratos-facturacion-mod-6/docs/DESIGN.md` §21.4).

### 7.2 Plan nutricional hacia producción

```mermaid
sequenceDiagram
    actor N as Nutricionista
    participant GW as Gateway
    participant PLA as BC2 plan
    participant CON as BC3 contratos
    participant CAT as BC4 catering
    participant PRO as BC5 produccion
    N->>GW: crear / actualizar plan
    GW->>PLA: POST/PATCH /planes
    PLA-->>N: 200 con el plan
    PLA--)CON: plan_nutricional.creado
    PLA--)CAT: plan_nutricional.creado (se vincula al calendario)
    PLA--)PRO: plan_nutricional.actualizado
    PRO->>PRO: reemplaza la réplica plan → día → recetas
    Note over PRO: la réplica resuelve las recetas de cada entrega del corte D-1
    PLA--)CAT: plan_nutricional.finalizado / cancelado
    Note over CAT: solo desvincula el plan; el calendario lo gobierna el contrato (D4)
```

### 7.3 Corte D-1, producción, paquetes, logística y entrega

```mermaid
sequenceDiagram
    participant CAT as BC4 catering
    participant PRO as BC5 produccion
    participant LOG as BC6 logistica
    participant PAC as BC1 pacientes
    actor R as Repartidor
    CAT->>CAT: TareaCorteEntregas (víspera, hora de corte, America/La_Paz)
    CAT--)PRO: entregas_del_dia.confirmadas (excluye días sin entrega)
    PRO->>PRO: orden de producción (origen CORTE) + paquetes con etiqueta
    PRO--)LOG: paquetes.listos (contratoCateringId real, nunca Guid.Empty)
    LOG->>LOG: registra paquetes por asignar; ruta optimizada
    LOG--)LOG: ruta.optimizada (informativo)
    R->>LOG: confirmar entrega o registrar incidencia
    alt entrega
        LOG--)PAC: entrega.confirmada (historial del paciente; evidencia en /evidencias/{id})
    else incidencia
        LOG--)PAC: incidencia_entrega.registrada (historial del paciente)
        LOG--)CAT: incidencia_entrega.registrada
        Note over CAT: solo PAQUETE_DANADO agrega un día de reposición (dia_reposicion.agregado, informativo)
    end
```

Cancelaciones: rige la regla de 2 días de anticipación. Con `contrato.cancelado`, BC4 cancela el calendario desde hoy + 2 días; hoy y mañana se entregan igual. `calendario.cancelado` lleva esas fechas y hace que BC6 saque de las rutas no iniciadas las paradas pendientes del paciente. BC5 no reacciona: el corte D-1 de esas fechas todavía no ocurrió. Si faltan coordenadas, BC5 envía las del centro de Santa Cruz (excepción vigente de D6).

## 8. Seguridad de punta a punta

```mermaid
sequenceDiagram
    actor C as Cliente
    participant GW as Gateway
    participant S as Servicio
    C->>GW: POST /auth/login (usuario, password)
    GW-->>C: 200 accessToken (HS256, claims sub, rol, paciente_id o repartidor_id si hay vínculo)
    C->>GW: GET /<prefijo>/... + Bearer
    GW->>GW: valida JWT (issuer, audience, firma, exp) y matriz de roles
    alt sin token o token inválido
        GW-->>C: 401 NO_AUTENTICADO
    else rol no permitido o varios claims rol
        GW-->>C: 403 ACCESO_DENEGADO
    else permitido
        GW->>S: reenvía con Authorization, sin el prefijo
        S->>S: revalida JWT, rol del endpoint y pertenencia
        S-->>C: 200 con JSON (por el gateway)
    end
```

| Tema | Regla | Cómo se cumple |
|---|---|---|
| Entrada única | S1 | Solo el gateway es público; los puertos directos de los servicios son de depuración |
| Emisión del token | S6 | `POST /auth/login` con cinco usuarios demo en memoria (`admin`, `nutricionista`, `paciente`, `cocina`, `repartidor`), uno por rol |
| Secreto, issuer y audience comunes, sin secretos versionados | S6 | Las mismas variables `JWT_SECRET`, `JWT_ISSUER`, `JWT_AUDIENCE` en el gateway y los seis servicios. Ningún secreto (JWT, RabbitMQ, bases, claves demo del gateway) se versiona ni tiene valor por defecto: cada repositorio lo lee de su `.env` y el compose (`${VAR:?…}`) o el servicio fallan al arrancar si falta. `JWT_ISSUER` y `JWT_AUDIENCE` no son secretos: tienen valor por defecto (`nurtricenter-gateway`, `nurtricenter-api`) en el compose y en la configuración, deben ser iguales en el gateway y en los seis servicios y el `.env` puede sobrescribirlos. `scripts/generar-env.ps1` escribe los 7 `.env` con valores aleatorios y coherentes |
| Revalidación | S2 | Cada servicio vuelve a validar el JWT; la autenticación está activada por defecto |
| Roles por endpoint | S3 | Cada endpoint declara sus roles; el gateway aplica su matriz de roles antes del reenvío |
| Rol único | S8 | Un token con más de un claim `rol` no tiene ningún rol: 403 `ACCESO_DENEGADO` en gateway y servicios, aunque uno sea `admin` |
| Pertenencia | S4 | Con rol `paciente`, el servicio compara el recurso con el claim `paciente_id`; el gateway lo emite al vincular el usuario `paciente` con un paciente de BC1 (`PUT /auth/usuarios/{usuario}/paciente`, solo `admin`); sin el claim, 403. `sub` es el nombre de usuario, no el `PacienteId`. Con rol `repartidor`, logística compara la ruta con el claim `repartidor_id` (`PUT /auth/usuarios/{usuario}/repartidor`, solo `admin`); sin el claim o con una ruta ajena, 403 |
| Evidencias | S5 | `GET /evidencias/{id}` de logística exige token (`admin`, `repartidor`; `paciente` solo las suyas); los archivos viven en PostgreSQL (`bytea`), no en disco |
| Autenticación por defecto | S8 | `FallbackPolicy` autenticada en los servicios .NET y en el gateway; solo `/health` es anónimo (más `/` y `/auth/login` en el gateway) |
| Límite de tasa | — | En el gateway: 10 logins/min (60 en el compose) y 300 solicitudes/min por IP, contadas antes de la autenticación |
| Documentación OpenAPI | — | Los servicios Python publican `/docs`, `/redoc` y `/openapi.json` solo con `APP_ENV=development`; en Docker no existen |

### 8.1 Catálogo de errores (D2.1)

Todo error responde `{ "codigo", "mensaje" }`, idéntico en los seis servicios y el gateway; el detalle técnico va al log, nunca a la respuesta. En resumen: las reglas de negocio, las validaciones, los recursos inexistentes y los ids mal formados responden 400; los conflictos, 409; la falta de token, 401; el rol insuficiente o el recurso ajeno, 403; un path inexistente, 404; una base o un broker inalcanzables, 503. Ninguna entrada realista produce un 500 y no se usa 422. La tabla canónica de casos, códigos y mensajes es la de [`REGLAS-MINIMAS.md`](REGLAS-MINIMAS.md) §2.2 (D2.1). Todo éxito es **200 con cuerpo JSON** (nunca 201 ni 204), en camelCase; las excepciones son el archivo de una evidencia y el mapa HTML de la demo (A5).

## 9. Descubrimiento y salud

**Consul (H1, R2).** Cada servicio se registra al arrancar con el nombre que usa el gateway (tabla 4.2), un check HTTP a `/health` cada 5 s (3 s de espera) y baja automática tras 1 minuto en estado crítico; se da de baja al apagarse. El registro se mantiene en segundo plano sin bloquear el arranque: cada 10 s la instancia comprueba que siga en el agente y, si Consul lo perdió (en modo `-dev`, al reiniciarse), lo rehace; los Python solo se registran si `CONSUL_URL` está definida. El gateway se registra como `api-gateway` (`ServiceDiscovery:Registro:Habilitado=true` en el compose) y mantiene una consulta bloqueante por servicio sobre las instancias en estado *passing*: un servicio que se apaga sale del balanceo de inmediato y uno caído en ≤ ~8 s (el check de 5 s más su espera), sin reiniciar el gateway. Con réplicas, el health check pasivo de YARP saca antes la que falla en el transporte (detalle en el `DESIGN.md` del gateway); sin destinos sanos responde 503 `SERVICIO_NO_DISPONIBLE`. Consul corre en modo `-dev` (sin persistencia): si se reinicia, el gateway conserva los últimos destinos sanos mientras no responde y los servicios se vuelven a registrar solos en ≤ 10 s.

**`/health` (H2).** Anónimo, comprueba la base **y** el broker, y responde 200 o 503 con un único formato:

```json
{ "estado": "DISPONIBLE", "componentes": [ { "nombre": "baseDeDatos", "estado": "DISPONIBLE" }, { "nombre": "broker", "estado": "NO_DISPONIBLE" } ] }
```

`estado` es `DISPONIBLE` o `NO_DISPONIBLE`. El gateway usa el mismo formato con `consul` en lugar de `baseDeDatos` y `broker` para RabbitMQ, sin descripciones. Un `/health` estático no está permitido porque Consul y el gateway enrutan según ese check.

## 10. Datos

Una base por servicio (*database per service*): ningún servicio lee la base de otro; lo compartido viaja por eventos y se guarda como réplica local (por ejemplo `PacientesCatering` y `PlanesReplica` en produccion, `planes_nutricionales_conocidos` en catering, `asesoramientos_habilitados` en plan, `pacientes_conocidos` en contratos).

| BC | Motor | Herramienta de migraciones | Cuándo se aplican |
|---|---|---|---|
| BC1 pacientes | SQL Server 2022 | EF Core | `Database.Migrate()` al arrancar |
| BC2 plan-nutricional | PostgreSQL 15 | Alembic (revisiones con SQL escrito a mano en `migrations/sql/`) | Contenedor `plan_nutricional_migrate`, una vez, antes de la API; sirve con volumen nuevo o existente |
| BC3 contratos | PostgreSQL 16 | EF Core | Al arrancar con `Database:MigrarAlArrancar=true` (el compose lo activa) |
| BC4 catering | PostgreSQL 15 | Alembic | Contenedor `catering_migrate`, una vez, antes de la API |
| BC5 produccion | SQL Server 2022 | EF Core | `Database.Migrate()` al arrancar |
| BC6 logistica | PostgreSQL 16 | EF Core | Al arrancar con `Database:MigrarAlArrancar=true` |

Fuentes: sección 14 de cada `docs/DESIGN.md` y los `docker-compose.yml`.

**Fechas de auditoría (D8).** Todo lo que se crea o modifica guarda `fecha_creacion` y `fecha_modificacion`, las fija la capa de persistencia (nunca el handler), se almacenan como instante (`timestamptz` o `datetimeoffset`) y se devuelven en **UTC-4** con `-04:00` (`fechaCreacion` / `fechaModificacion` en .NET y camelCase en HTTP).

**Reloj de negocio (D7).** El «hoy» del negocio se calcula en `America/La_Paz` con un reloj inyectable (`TimeProvider` en .NET, puerto `Reloj` en Python), nunca con `DateTime.Now` ni `date.today()` dentro de la lógica. Eso hace deterministas la regla de 2 días de catering y el corte D-1.

**Evidencias de logística.** Las fotos y firmas se guardan en la tabla `evidencias` (`bytea`, con SHA-256) en la misma transacción que la constancia o la incidencia; son inmutables y se sirven por `GET /evidencias/{id}` autorizado. No hay volumen de archivos.

## 11. Despliegue y ejecución

Todo corre en Docker, en la red externa `nurtricenter_net`. `docker-compose.sistema.yml` (proyecto `nurtricenter`, en el repositorio `nurtricenter-sistema-mod-6`) define la infraestructura y los seis servicios con las imágenes que publica en GHCR el release de cada repositorio; el sistema completo se levanta con un solo comando. Lo genera `herramientas/unir_compose.py` a partir del compose de cada repositorio (quita `build:` y cambia la imagen por `ghcr.io/nurtricenter-sistema-mod-6/<repo>:${<SERVICIO>_TAG:-latest}`).

| Archivo | Contenido |
|---|---|
| `../ms-api-gateway-mod-6/docker-compose.yml` (proyecto `nurtricenter-infra`) | `consul`, `rabbitmq` y `gateway`, con `depends_on` por healthcheck |
| `docker-compose.sistema.yml` (proyecto `nurtricenter`) | Generado: el anterior y el compose de cada repositorio de servicio (el de plan se llama `ms-plan-nutricional-docker-compose.yml`), por imágenes de GHCR |
| `../<repo>/docker-compose.yml` | La API y su base propia; los de catering y plan añaden su contenedor de migraciones |

El compose de cada repositorio sigue sirviendo para levantar ese servicio solo (con `build: .`), sobre la infraestructura del repositorio del gateway.

**Secretos (S6).** El sistema completo interpola un único `.env` en la raíz de este repositorio (`scripts/generar-env.ps1`);
cada repositorio de servicio tiene además su `.env.example` con los mismos nombres para levantarlo solo.
Los compartidos (`JWT_*`, `RABBITMQ_*`) son los mismos para todos; cada servicio agrega la contraseña de su base
(`<SERVICIO>_DB_PASSWORD`) y el gateway las claves demo (`CLAVE_<ROL>`). Las bases y RabbitMQ fijan la contraseña al crear
su volumen: regenerar los secretos exige recrear los volúmenes. Las migraciones de catering y plan corren con
`AUTH_HABILITADA=false` (no atienden HTTP, no reciben el secreto). La guía de cada servicio está en la sección «Cómo
levantarlo» de su `README.md`.

### 11.1 Contenedores (17)

| Servicio de compose | Imagen | Puerto host → contenedor |
|---|---|---|
| `consul` | `hashicorp/consul:1.20` (`-dev`, con UI) | 8500 → 8500 |
| `rabbitmq` | `rabbitmq:3.13-management` | 5672 → 5672, 15672 → 15672 |
| `gateway` (contenedor `api-gateway`) | `ghcr.io/nurtricenter-sistema-mod-6/ms-api-gateway-mod-6` | 5000 → 8080 |
| `pacientes_api` + `pacientes_db` | `ghcr.io/nurtricenter-sistema-mod-6/ms-pacientes-evaluacion-mod-6` + `mssql/server:2022-latest` | 5144 → 8080; 1433 → 1433 |
| `produccion_api` + `produccion_db` | `ghcr.io/nurtricenter-sistema-mod-6/ms-produccion-alimentos-mod-6` + `mssql/server:2022-latest` | 5234 → 8080; 1434 → 1433 |
| `contratos_api` + `contratos_db` | `ghcr.io/nurtricenter-sistema-mod-6/ms-contratos-facturacion-mod-6` + `postgres:16` | 5030 → 8080; 5435 → 5432 |
| `logistica_api` + `logistica_db` | `ghcr.io/nurtricenter-sistema-mod-6/ms-logistica-entrega-mod-6` + `postgres:16` | 5060 → 8080; 5436 → 5432 |
| `catering_api` + `catering_db` + `catering_migrate` | `ghcr.io/nurtricenter-sistema-mod-6/ms-catering-mod-6` (API y migraciones) + `postgres:15` | 8020 → 8000; 5433 → 5432 (`CATERING_DB_PORT`) |
| `plan_nutricional_api` + `plan_nutricional_db` + `plan_nutricional_migrate` | `ghcr.io/nurtricenter-sistema-mod-6/ms-plan-nutricional-mod-6` (API y migraciones) + `postgres:15` | 8010 → 8000; 5434 → 5432 |

### 11.2 Orden de arranque

1. `consul` y `rabbitmq` (el gateway espera a que ambos estén *healthy*).
2. `api-gateway`.
3. Cada base de datos, y después su API (`depends_on` por healthcheck). En catering y plan nutricional, `catering_migrate` y `plan_nutricional_migrate` corren las migraciones y terminan antes de la API.
4. Los servicios se registran en Consul y mantienen el registro y sus consumidores se reconectan solos si RabbitMQ tarda.

### 11.3 Cómo levantarlo y probarlo

```powershell
cd nurtricenter-sistema-mod-6
pwsh -File scripts/generar-env.ps1   # una vez: el .env único con secretos aleatorios (conserva los valores existentes)
./scripts/levantar.ps1          # crea nurtricenter_net si falta, descarga las imágenes y levanta todo (genera el .env si falta)
./scripts/levantar.ps1 -Bajar   # detiene y elimina los contenedores (no borra volúmenes)
powershell -ExecutionPolicy Bypass -File pruebas/flujo-e2e.ps1      # flujo completo solo por el gateway
pwsh -File pruebas/flujo-e2e.ps1                                    # lo mismo en macOS y Linux (PowerShell 7)
powershell -ExecutionPolicy Bypass -File pruebas/sonda-cruzada.ps1  # mismas entradas inválidas a los seis servicios
```

| Prueba | Qué comprueba |
|---|---|
| `pruebas/flujo-e2e.ps1` | Gateway y descubrimiento, seguridad, catálogo, `paciente.registrado`, asesoramiento habilitado (y el 400 `ASESORAMIENTO_NO_HABILITADO` sin él), `plan_nutricional.creado`, saga de catering, `paquetes.listos`, `entrega.confirmada` e historial de entregas del paciente, `evaluacion.registrada` y pertenencia (S4), todo esperando a que cada evento llegue por el broker |
| `pruebas/sonda-cruzada.ps1` | Estándar de respuestas (A5, D2, D2.1): `ID_INVALIDO`, `<ENTIDAD>_NO_ENCONTRADO`, 403, `SOLICITUD_INVALIDA`, 415, 404 de path, y ninguna 5xx, idénticos en los seis servicios |
| Colección Postman `pruebas/postman/NUR-TRICENTER-Defensa.postman_collection.json` | Recorrido de la defensa (infraestructura viva, seguridad, flujo por eventos) con `local.postman_environment.json` (lo genera `generar-env.ps1` con las claves demo; `NUR-TRICENTER-Local` es la plantilla sin claves) |
| `dotnet test` / `uv run pytest` en cada servicio | Unitarias, de integración (bases reales con Testcontainers o la base de tests; necesitan Docker) y de contrato (Pact) |

Consolas: Consul `http://localhost:8500/ui`, RabbitMQ `http://localhost:15672` (`RABBITMQ_USER` / `RABBITMQ_PASSWORD` del `.env`), gateway `http://localhost:5000`.

**Demo del Outbox.** `docker stop rabbitmq`; registrar un paciente (responde 200 y el evento queda pendiente en `OutboxMessages`); `docker start rabbitmq`: en unos segundos el relay publica y ms-contratos lo recibe.

## 12. Decisiones transversales y desviaciones conocidas

### 12.1 Decisiones

| Decisión | Motivo | Regla |
|---|---|---|
| Comunicación interna solo por eventos; cada servicio guarda réplicas de lo que necesita | R6 y autonomía de cada BC | A4 |
| Un único exchange topic y una cola por servicio, con DLX y una `.dlq` por consumidor | Un solo modelo de topología verificable en RabbitMQ | M1–M3 |
| Outbox e Inbox transaccionales en los seis servicios, más manejadores idempotentes | Entrega al menos una vez sin perder ni duplicar efectos | M4–M6 |
| Los payloads conservan el estilo de su productor; los consumidores toleran ambos | No romper contratos que funcionan entre equipos | M7 |
| Saga de contratación de catering orquestada por BC3, con factura al confirmar y compensación por `contrato.anulado` | Evitar una factura emitida sin calendario | Catálogo §5.1 |
| El contrato gobierna el ciclo del calendario; `plan_nutricional.cancelado` solo desvincula el plan | El plan cancelado no cancela un catering contratado | D4 |
| Corte D-1 publicado por catering; producción genera la orden y los paquetes del día | La producción se hace el día anterior con las entregas confirmadas | D4, D5 |
| JWT HS256 emitido por el gateway, con secreto, issuer y audience comunes y revalidación en cada servicio | Defensa en profundidad sin un Identity Provider | S2, S6 |
| Matriz de roles como configuración (`matriz-roles.json`) y comodín solo `admin` | Lo no declarado queda cerrado por defecto | S3 |
| Errores uniformes `{codigo, mensaje}`, éxito siempre 200 con JSON y camelCase | Un solo contrato HTTP para los seis servicios | A5, D2 |
| Evidencias en PostgreSQL detrás de autenticación | Sin archivos sueltos ni acceso anónimo | S5 |
| Reloj de negocio inyectable en `America/La_Paz`; fechas de auditoría en `-04:00` | Reglas de fechas deterministas y datos auditables | D7, D8 |
| Rutas del gateway fijas (no generadas desde Consul) | Más explícito y verificable | — |
| MediatR 12.5.0 fijo en todos los servicios .NET | Desde la 13 exige licencia | — |

### 12.2 Desviaciones y brechas abiertas

| Tema | Detalle | Estado |
|---|---|---|
| Coordenadas por defecto (D6) | Centro de Santa Cruz cuando catering no las informa; el contrato de catering nunca es `Guid.Empty` | Excepción aceptada hasta que catering geolocalice |
| Gateway | Usuarios demo y vínculos usuario → paciente en memoria (se pierden al reiniciar); claves demo en memoria (de `CLAVE_<ROL>`); Consul en modo `-dev` | Alcance de la defensa; en producción vendría de un Identity Provider |
| Colección Postman | Varios eventos con efecto (`contrato.cancelado` / `.completado` / `.anulado`, `calendario.rechazado` / `.cancelado`, `plan_nutricional.finalizado` / `.cancelado`) no tienen request en la colección; están cubiertos por tests | Menor |

## 13. Índice de documentos

| Documento | Contenido |
|---|---|
| [`CLAUDE.md`](CLAUDE.md) | Guía de trabajo del repositorio |
| [`Defensa_Final_Modulo_5.txt`](Defensa_Final_Modulo_5.txt) | Requerimientos R1–R6 |
| [`CASO-DE-ESTUDIO.md`](CASO-DE-ESTUDIO.md) | El negocio |
| [`REGLAS-MINIMAS.md`](REGLAS-MINIMAS.md) | Reglas comunes A, D, M, S, H, K y catálogo de errores D2.1 |
| [`ESTADO-IMPLEMENTACION.md`](ESTADO-IMPLEMENTACION.md) | Estado del sistema y catálogo de eventos (§5) |
| [`../ms-api-gateway-mod-6/docs/DESIGN.md`](../ms-api-gateway-mod-6/docs/DESIGN.md) | Diseño del API Gateway |
| [`../ms-pacientes-evaluacion-mod-6/docs/DESIGN.md`](../ms-pacientes-evaluacion-mod-6/docs/DESIGN.md) | Diseño de BC1 |
| [`../ms-plan-nutricional-mod-6/docs/DESIGN.md`](../ms-plan-nutricional-mod-6/docs/DESIGN.md) | Diseño de BC2 |
| [`../ms-contratos-facturacion-mod-6/docs/DESIGN.md`](../ms-contratos-facturacion-mod-6/docs/DESIGN.md) | Diseño de BC3 |
| [`../ms-catering-mod-6/docs/DESIGN.md`](../ms-catering-mod-6/docs/DESIGN.md) | Diseño de BC4 |
| [`../ms-produccion-alimentos-mod-6/docs/DESIGN.md`](../ms-produccion-alimentos-mod-6/docs/DESIGN.md) | Diseño de BC5 |
| [`../ms-logistica-entrega-mod-6/docs/DESIGN.md`](../ms-logistica-entrega-mod-6/docs/DESIGN.md) | Diseño de BC6 |
| [`documentacion/FLUJO_PRESENTACION.md`](documentacion/FLUJO_PRESENTACION.md) | Guion de la presentación |
