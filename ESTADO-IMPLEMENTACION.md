# Estado de implementación — Nur-tricenter

> Qué cumple hoy el sistema frente a la defensa final del Módulo 5 (`Defensa_Final_Modulo_5.txt`) y al caso de
> estudio (`CASO-DE-ESTUDIO.md`), y el **catálogo de eventos de integración** (§5), que es el contrato entre
> servicios que cita el código. Cómo está construido el sistema: [`ARQUITECTURA.md`](ARQUITECTURA.md). El
> interior de cada servicio: su `docs/DESIGN.md`. Las rutas son relativas a la raíz de este repositorio; `../<repo>-mod-6/` es un repositorio hermano.

## Requerimientos de la defensa

| Id | Requerimiento |
|----|---------------|
| R1 | API Gateway para exponer los microservicios al exterior |
| R2 | Service Discovery para registro y descubrimiento |
| R3 | Integración de los microservicios del diplomado |
| R4 | Seguridad en los endpoints |
| R5 | Patrón Transactional Outbox |
| R6 | Comunicación interna asíncrona mediante broker (salvo excepción justificada) |

---

## 1. Resumen ejecutivo

| Componente | R1 | R2 | R3 | R4 | R5 | R6 | Caso de estudio |
|---|:-:|:-:|:-:|:-:|:-:|:-:|---|
| ms-api-gateway | ✅ | ✅ | ✅ | ✅ | n/a | n/a | n/a |
| BC1 pacientes (katering) | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ⚠️ parcial |
| BC2 plan nutricional (luis) | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ⚠️ parcial |
| BC3 contratos (elvis) | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |
| BC4 catering (luis) | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |
| BC5 producción (katering) | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |
| BC6 logística (elvis) | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |

✅ cumple · ⚠️ cumple con observaciones (§3) · n/a no aplica. R1 en un servicio significa «está ruteado por el
gateway».

**Conclusión:** los seis requerimientos están implementados en todo el sistema.

- R1: el gateway (YARP) es la única entrada pública; cada servicio tiene un prefijo fijo (`ARQUITECTURA.md` §4).
- R2: cada servicio se registra en Consul con un check a `/health` que comprueba base y broker, y mantiene su
  registro si Consul lo pierde; el gateway enruta solo a instancias sanas (`ARQUITECTURA.md` §9).
- R3: seis servicios de tres equipos, levantados juntos con `docker-compose.sistema.yml` y
  probados de punta a punta solo por el gateway (`pruebas/flujo-e2e.ps1`).
- R4: JWT emitido por el gateway; matriz de roles en el gateway y otra vez roles y pertenencia (`paciente_id`,
  `repartidor_id`) en cada servicio (`ARQUITECTURA.md` §8).
- R5: cada servicio publica por su outbox en la misma transacción que el agregado y guarda el inbox en la misma
  transacción que el efecto (`ARQUITECTURA.md` §5.3).
- R6: ningún servicio llama a otro por HTTP en tiempo de ejecución; todo pasa por RabbitMQ (A4).

---

## 2. Estado por servicio

| Servicio | Diseño | Qué cubre del caso de estudio |
|---|---|---|
| ms-api-gateway | [DESIGN](../ms-api-gateway-mod-6/docs/DESIGN.md) | Entrada única, login y JWT, matriz de roles, límite de tasa, descubrimiento por Consul |
| BC1 pacientes | [DESIGN](../ms-pacientes-evaluacion-mod-6/docs/DESIGN.md) | Registro del paciente, consulta inicial (medición y anamnesis), evaluaciones periódicas, evolución de las mediciones e historial de entregas con su constancia o incidencia; el paciente solo ve lo suyo |
| BC2 plan nutricional | [DESIGN](../ms-plan-nutricional-mod-6/docs/DESIGN.md) | Plan de 15 o 30 días con tiempos de comida y recetas, catálogo de recetas y plantillas; el plan exige un asesoramiento contratado y activo (I-P8) |
| BC3 contratos | [DESIGN](../ms-contratos-facturacion-mod-6/docs/DESIGN.md) | Contratación de asesoramiento, catering y evaluación; facturación al contratar; controles facturados aparte sin catering activo; saga de catering; cierre por vencimiento |
| BC4 catering | [DESIGN](../ms-catering-mod-6/docs/DESIGN.md) | Calendario por días contratados, dirección por día, direcciones habituales, días sin entrega, regla de 2 días, corte D-1 y día de reposición |
| BC5 producción | [DESIGN](../ms-produccion-alimentos-mod-6/docs/DESIGN.md) | Producción el día anterior con las entregas confirmadas: orden, porciones y paquetes etiquetados con las recetas del plan |
| BC6 logística | [DESIGN](../ms-logistica-entrega-mod-6/docs/DESIGN.md) | Rutas con geolocalización, capacidad y disponibilidad del repartidor, constancia de entrega con foto o firma, incidencias |

La ficha técnica de cada servicio (stack, puertos, base, nombre en Consul, outbox) está en `ARQUITECTURA.md` §4.

---

## 3. Límites conocidos del caso de estudio

| Servicio | Límite | Estado |
|---|---|---|
| BC1 pacientes | La solicitud de análisis clínicos no está modelada | Fuera del alcance implementado |
| BC2 plan nutricional | El plan no se basa en la evaluación del paciente (no la consume) | Fuera del alcance implementado |
| BC2 plan nutricional | Un plan de asesoramiento admite 30 días: el caso pide 15, pero el plan no valida la duración contra el servicio contratado | Desviación conocida |
| BC2 plan nutricional | Las recetas se copian al plan como snapshot del catálogo; no se exige al menos una receta por tiempo; `plantilla_origen_id` se publica siempre `null` | Decisión documentada (K5) |
| BC4 catering | No consume la constancia de entrega ni geolocaliza las direcciones | Fuera del alcance implementado |
| BC5 producción | Sin coordenadas en la entrega, el paquete sale con las del centro de Santa Cruz | Excepción aceptada de D6 |

Las demás desviaciones transversales están en `ARQUITECTURA.md` §12.2.

---

## 4. Cómo leer el catálogo

- Todos los eventos viajan por el exchange topic `nurtricenter.events` y se publican por el outbox del productor.
  La topología (colas, DLQ, reintentos) está en `ARQUITECTURA.md` §5.2.
- **Estilo (M7):** los productores .NET publican en camelCase y los Python en snake_case; los consumidores toleran
  ambos. Ids como UUID en texto, fechas de negocio `YYYY-MM-DD`, instantes de auditoría como timestamp ISO 8601.
- **Consumidores, con efecto:** el evento cambia el estado del consumidor (réplica, read model o agregado).
- **Consumidores, solo log:** el servicio lo recibe y lo registra sin actuar.
- **M8:** todo evento tiene un consumidor con efecto o está marcado **informativo**, con su motivo.
- Un contrato cambia primero aquí, después en el productor y por último en los consumidores (G2).

---

## 5. Catálogo de eventos de integración

Convenciones de lectura en §4.

| Routing key | Productor | Consumidores, con efecto | Consumidores, solo log | Campos principales |
|---|---|---|---|---|
| `paciente.registrado` | pacientes | contratos | produccion | pacienteId, nombre, nroIdentificacion, contacto{telefono,email,direccion}, fechaRegistro · `fechaRegistro` = instante de auditoría, timestamp ISO 8601 (M7) |
| `evaluacion.registrada` | pacientes | contratos | — | pacienteId, evaluacionId, fecha, tipo (siempre `"CONTROL"`) |
| `servicio.contratado` | contratos | catering (CATERING), produccion, plan (ASESORAMIENTO: habilita la creación de planes, I-P8) | — | contratoId, pacienteId, pacienteNombre, nroIdentificacion, tipoServicio, duracionDias?, fechaInicio |
| `factura.emitida` | contratos | — (**informativo**, M8: deja constancia de la factura para contabilidad externa y la futura app del paciente; nadie del sistema actúa sobre ella) | — | facturaId, pacienteId, origen, referenciaId, monto (número JSON, excepción M7), moneda, fecha |
| `contrato.cancelado` | contratos | catering, plan (revoca el asesoramiento) | logistica (las fechas llegan en `calendario.cancelado`) | contratoId, pacienteId, tipoServicio, facturaId, fechaCancelacion, motivo? · `fechaCancelacion` = día de negocio de La Paz, `yyyy-MM-dd` |
| `contrato.completado` | contratos | catering | — | contratoId, pacienteId, tipoServicio, fechaFin |
| `contrato.confirmado` | contratos | — (**informativo**, M8: marca el fin de la saga; la factura sale en `factura.emitida`) | — | ver §5.1 |
| `contrato.anulado` | contratos | catering, produccion | — | ver §5.1 |
| `plan_nutricional.creado` | plan | catering, contratos | — | plan_id, paciente_id, fecha_inicio, fecha_fin, duracion_dias, estado, plantilla_origen_id, necesidad{…} |
| `plan_nutricional.actualizado` | plan | produccion (réplica plan → día → recetas; cada evento reemplaza la réplica completa) | — | plan_id, paciente_id, fechas, estado, dias[{numero_dia, fecha, tiempos_comida[{tipo, recetas[…]}]}] |
| `plan_nutricional.finalizado` | plan | catering | — | plan_id, paciente_id, fecha_fin |
| `plan_nutricional.cancelado` | plan | catering (solo desvincula el plan, D4) | — | plan_id, paciente_id, cancelado_el |
| `calendario.creado` | catering | produccion, contratos (saga) | — | calendario_id, paciente_id, contrato_id? (null si lo creó un admin: contratos lo confirma sin efecto), plan_nutricional_id?, fecha_inicio, fecha_fin, total_dias, direccion_entrega{…, latitud, longitud}, direccion_pendiente (`true` si la dirección quedó «Por definir»; producción no la guarda) |
| `calendario.rechazado` | catering | contratos (saga: compensación) | — | contrato_id, paciente_id, motivo_codigo (`DURACION_INVALIDA` \| `FECHAS_INVALIDAS` (fin anterior al inicio) \| `FECHA_FUERA_DEL_RANGO_ADMITIDO` \| `FECHA_INICIO_ILEGIBLE` \| `CALENDARIO_SOLAPADO` \| `CONTRATO_ANULADO`; un código por caso), motivo |
| `dia_reposicion.agregado` | catering | — (**informativo**, M8: auditoría del calendario; la fecha nueva ya viaja en el corte D-1) | — | calendario_id, entrega_id, paciente_id, fecha_entrega, fecha_fin, motivo |
| `entregas_del_dia.confirmadas` | catering | produccion | — | ver §5.1 |
| `direccion_entrega.cambiada` | catering | produccion | — | calendario_id, entrega_id, paciente_id, fecha_entrega, origen, direccion_anterior, direccion_nueva, nombre_direccion_habitual? (opcional: solo con `origen = DIRECCION_HABITUAL`; produccion lo ignora) |
| `dia_sin_entrega.marcado` | catering | — (**informativo**, M8: el corte D-1 ya excluye los días sin entrega) | produccion | calendario_id, entrega_id, paciente_id, fecha_entrega, motivo |
| `calendario.cancelado` | catering | logistica | produccion | calendario_id, paciente_id, fechas_canceladas[] · solo las fechas desde hoy + 2 días (regla de anticipación): hoy y mañana se entregan igual |
| `calendario.completado` | catering | — (**informativo**, M8: auditoría; el cierre lo hace `contrato.completado`) | produccion | calendario_id, paciente_id, fecha_fin, entregas_realizadas, dias_sin_entrega |
| `orden.cancelada` | produccion | — (**informativo**, M8: auditoría de producción) | — | ordenId, motivo, fechaCancelacion · `fechaCancelacion` = instante de auditoría, timestamp ISO 8601 (M7) |
| `paquetes.listos` | produccion | logistica | — | fecha, paquetes[{paqueteId, pacienteId, pacienteNombre, direccionEntrega{…, coordenadas}, contratoCateringId, etiqueta{…}}]. `pacienteNombre` es obligatorio para logistica. `contratoCateringId` es siempre el contrato real de la réplica (sin él, produccion responde 409 `CONTRATO_PENDIENTE` y no publica; nunca `Guid.Empty`, D6). Las coordenadas pueden ser las de por defecto (excepción D6). Por la misma excepción, `direccionEntrega.zona` es `"Sin zona"` si la entrega no la trae y `direccionEntrega.ciudad` es siempre `"Santa Cruz de la Sierra"` |
| `ruta.optimizada` | logistica | — (**informativo**, M8: seguimiento de la ruta para la futura app del repartidor y del paciente) | — | rutaId, repartidorId, fecha, paradas[…] |
| `entrega.confirmada` | logistica | pacientes (historial de entregas del paciente) | — | rutaId, paradaId, paqueteId, pacienteId, pacienteNombre, constancia{tipo, urlEvidencia, receptorNombre, fechaHora, coordenadasConfirmacion?} · `coordenadasConfirmacion` = `{latitud, longitud}`, presente aunque valga `null` (M7) · `urlEvidencia` = `/evidencias/{evidenciaId}`, servida con autenticación (S5) |
| `incidencia_entrega.registrada` | logistica | catering (solo `PAQUETE_DANADO`), pacientes (historial de entregas) | — | rutaId, paradaId, paqueteId, pacienteId, pacienteNombre, contratoCateringId, motivo, descripcion, fechaHora, urlFoto? · `urlFoto` = `/evidencias/{evidenciaId}` (S5) |

**Lectura del catálogo**

- **M8:** todo evento tiene un consumidor con efecto o está marcado **informativo** en la columna «con efecto», con su motivo. Son informativos `factura.emitida`, `contrato.confirmado`, `dia_reposicion.agregado`, `dia_sin_entrega.marcado`, `calendario.completado`, `orden.cancelada` y `ruta.optimizada`. La columna «solo log» lista quién los registra sin actuar.
- La cancelación respeta los 2 días de anticipación: catering cancela desde hoy + 2 días y publica esas fechas en `calendario.cancelado`, que tiene efecto en logistica (saca de las rutas no iniciadas las paradas pendientes del paciente en esas fechas). Como el corte D-1 de esas fechas todavía no ocurrió, produccion no necesita reaccionar. `contrato.cancelado` solo se registra en logistica.

### 5.1 Saga de contratación de catering y corte D-1

Contratos campo a campo de los eventos de la saga y del corte D-1.

| Routing key | Productor | Consumidores, con efecto | Campos |
|---|---|---|---|
| `entregas_del_dia.confirmadas` | catering (job diario en D-1, hora de corte configurable `CORTE_HORA`, 18:00 por defecto, zona `America/La_Paz`) | produccion: genera automáticamente la orden de producción y los paquetes del día | fecha_entrega, entregas[{entrega_id, calendario_id, contrato_id, paciente_id, plan_nutricional_id?, numero_dia, direccion_entrega{…, latitud, longitud}, direccion_pendiente}]. Excluye los días sin entrega y usa la dirección vigente del día. Un evento por fecha; un segundo corte de la misma fecha no duplica la orden (idempotencia por `fecha_entrega`). `contrato_id` es null para un calendario creado por un admin; una fecha sin entregas no se publica; `direccion_pendiente: true` marca la entrega cuya dirección el paciente nunca definió (producción y logística deciden); si el servicio estuvo caído desde la hora de corte hasta la medianoche, antes de la hora de corte del día siguiente se publica tarde el corte de **ese** día (solo hoy). |
| `calendario.creado` (campo `contrato_id`) | catering | contratos (saga) | `contrato_id`, además de los campos de §5 |
| `calendario.rechazado` | catering | contratos (saga: compensación) | contrato_id, paciente_id, motivo_codigo, motivo |
| `contrato.confirmado` | contratos | — (informativo: marca el fin de la saga; la factura sale en `factura.emitida`) | contratoId, pacienteId, tipoServicio, facturaId, fechaConfirmacion · `fechaConfirmacion` = instante de auditoría, timestamp ISO 8601 (M7) |
| `contrato.anulado` | contratos | catering (descarta el calendario si llegó a crearse: estado `DESCARTADO`, idempotente), produccion (limpia el contrato de la réplica `PacienteCatering`, idempotente) | contratoId, pacienteId, tipoServicio, motivoCodigo (`CALENDARIO_RECHAZADO` \| `TIMEOUT`), motivo, fechaAnulacion · `fechaAnulacion` = instante de auditoría, timestamp ISO 8601 (M7) |

**Saga de contratación de catering (orquestada por ms-contratos).**

1. Al contratar CATERING, el contrato nace en `PENDIENTE_CONFIRMACION` y se publica `servicio.contratado`.
2. Catering intenta crear el calendario:
   - si lo logra, publica `calendario.creado` con `contrato_id`, y contratos pasa el contrato a `ACTIVO`, emite la factura (`factura.emitida`) y publica `contrato.confirmado`;
   - si no puede (duración distinta de 15 o 30, fechas inválidas, calendario solapado, o el contrato ya llegó anulado con `contrato.anulado`), publica `calendario.rechazado`, y contratos pasa el contrato a `ANULADO` y publica `contrato.anulado` (compensación).
3. Un job de contratos anula con `TIMEOUT` los contratos `PENDIENTE_CONFIRMACION` que no recibieron respuesta en el plazo configurable (10 min por defecto).

La factura se emite al confirmar, que sigue siendo «al momento de la contratación» del caso de estudio. Así no hace falta compensar una factura ya emitida. ASESORAMIENTO no pasa por la saga: se confirma y factura de inmediato.

