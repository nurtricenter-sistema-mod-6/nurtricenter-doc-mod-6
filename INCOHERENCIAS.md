# Incoherencias

Registro global del sistema: contradicciones entre documentos y código de cualquier servicio o del gateway.
Solo el usuario las resuelve. Las rutas de las entradas anteriores a la separación (Módulo 5) son las del monorepo `api-integracion`; las nuevas, relativas a la raíz de `nurtricenter-sistema-mod-6`.

<!--
### INC-<n> · <servicio> · <título en una línea>
- **Fuente A dice:** <cita textual + archivo y sección>
- **Fuente B dice:** <cita textual + archivo y sección>
- **Por qué no puedo continuar:** <qué decisión concreta bloquea>
- **Opciones:** A) … B) …
- **Recomendación:** <una, con motivo técnico>
- **Decisión del usuario:** <fecha y opción, cuando la haya>
- **Estado:** <ABIERTA o RESUELTA — opción X>
-->

## Abiertas

### INC-1 · ms-contratos-facturacion (BC3) · La carrera de C15 contra `ux_servicios_catalogo_tipo_activo` responde `CONFLICTO_DE_DATOS`
- **Fuente A dice:** «Restricción única o FK sin índice de negocio / concurrencia optimista | 409 | `CONFLICTO_DE_DATOS` / `CONFLICTO_DE_CONCURRENCIA`» (`elvis/ms-contratos-facturacion-modulo2/CLAUDE.md` §5, D2.1, línea 120). `ux_servicios_catalogo_tipo_activo` es un índice de negocio: «Respalda una invariante» (C15) (`elvis/ms-contratos-facturacion-modulo2/docs/DESIGN.md` §14.3, línea 1263).
- **Fuente B dice:** `TraducirErrorDeBase` traduce a un código de catálogo solo `ux_contratos_catering_activo_por_paciente` (→ `C3_CATERING_YA_ACTIVO`), y cualquier otra `UniqueViolation` sale como `ErroresGenericos.ConflictoDeDatos` (`elvis/ms-contratos-facturacion-modulo2/src/Contratos.WebApi/Middleware/ExceptionHandlingMiddleware.cs:81-85`). DESIGN §13.4 (línea 1084) documenta solo la excepción de C3.
- **Qué hace el código hoy:** si dos `POST /api/servicios` del mismo tipo pasan a la vez la comprobación de `CrearServicioCatalogoCommandHandler`, el segundo responde 409 `CONFLICTO_DE_DATOS` en vez de 409 `C15_SERVICIO_TIPO_YA_ACTIVO`.
- **Por qué no puedo continuar:** no bloquea nada. Severidad baja: solo ocurre en una carrera.
- **Opciones:** A) Traducir también `ux_servicios_catalogo_tipo_activo` → `C15_SERVICIO_TIPO_YA_ACTIVO` en el middleware, con su fila en DESIGN §13.4 y un test en `MiddlewareDeErroresTests` (RED→GREEN). B) Dejar el código como está y registrarlo como desviación en DESIGN §19.
- **Recomendación:** A. Trata C15 igual que C3 y cumple D2.1: un índice de negocio responde con el código de su invariante.
- **Decisión del usuario:** —
- **Estado:** ABIERTA

### INC-2 · ms-produccion-alimentos (BC5) · `CANTIDAD_DE_EVENTOS_INVALIDA` se responde en el controlador y no vive en `ErroresProduccion`
- **Fuente A dice:** «**Propios** (`Domain/Errores/ErroresProduccion.cs`)», con `CANTIDAD_DE_EVENTOS_INVALIDA` en la tabla (`katering/ms-produccion-alimentos/docs/DESIGN.md` §13, líneas 387 y 399); «Los códigos de negocio viven en `Domain/Errores/ErroresProduccion.cs`; la traducción a HTTP, en `Api/Middleware/ExceptionHandlingMiddleware.cs`» (`katering/ms-produccion-alimentos/README.md:134`); `ExceptionHandlingMiddleware` «es el único lugar donde una excepción se vuelve HTTP» (`katering/ms-produccion-alimentos/CLAUDE.md` §2).
- **Fuente B dice:** `return BadRequest(new { codigo = "CANTIDAD_DE_EVENTOS_INVALIDA", mensaje = ... })` (`katering/ms-produccion-alimentos/MsProduccionAlimentos.Api/Controllers/IntegracionController.cs:31`). `ErroresProduccion.cs` no define ese código y no pasa por `DomainException`.
- **Qué hace el código hoy:** `GET /api/integracion/eventos-recibidos?cantidad=` fuera de 1..200 responde 400 con el cuerpo `{codigo, mensaje}` correcto, pero armado en el controlador. Test: `MsProduccionAlimentos.IntegrationTests/Errores/ErroresHttpIntegrationTests.cs:271`.
- **Por qué no puedo continuar:** no bloquea nada. Severidad baja: el comportamiento HTTP es el documentado; solo difiere dónde vive el código.
- **Opciones:** A) Agregar `ErroresProduccion.CantidadDeEventosInvalida(max)` (Validación) y lanzarlo desde el controlador; la respuesta no cambia y el test existente sigue valiendo. B) Dejar el código y corregir `DESIGN.md` §13 y `README.md` para decir que ese código lo responde `IntegracionController` directamente.
- **Recomendación:** A. Deja un solo lugar para los códigos de negocio y una sola traducción a HTTP, como ya prometen los documentos.
- **Decisión del usuario:** —
- **Estado:** ABIERTA

## Resueltas
