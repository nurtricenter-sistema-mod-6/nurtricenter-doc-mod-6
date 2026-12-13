# nurtricenter-sistema-mod-6

Repositorio de sistema de NUR-TRICENTER (Módulo 6): documentación transversal, compose del sistema completo,
`.env` único, pruebas de punta a punta y guion de la demo. El código de cada servicio vive en su propio repositorio
`*-mod-6`, separado del monorepo `api-integracion` del Módulo 5 con su historial.

## Repositorios

| Repositorio | BC | Stack | Puerto host |
|---|---|---|---|
| `ms-api-gateway-mod-6` | — | .NET 8, YARP, Consul, JWT | 5000 |
| `ms-pacientes-evaluacion-mod-6` | BC1 | .NET 8, EF 8 | 5144 |
| `ms-plan-nutricional-mod-6` | BC2 | Python 3.12, FastAPI, uv | 8010 |
| `ms-contratos-facturacion-mod-6` | BC3 | .NET 10, EF 10 | 5030 |
| `ms-catering-mod-6` | BC4 | Python 3.12, FastAPI, uv | 8020 |
| `ms-produccion-alimentos-mod-6` | BC5 | .NET 8, EF 8 | 5234 |
| `ms-logistica-entrega-mod-6` | BC6 | .NET 10, EF 10 | 5060 |

Todos se clonan como carpetas hermanas de este (la documentación los enlaza como `../<repo>`).

## Contenido

| Ruta | Qué es |
|---|---|
| `REGLAS-MINIMAS.md`, `ESTADO-IMPLEMENTACION.md` (§5 catálogo de eventos), `ARQUITECTURA.md`, `CASO-DE-ESTUDIO.md` | Fuentes de verdad transversales (ver `CLAUDE.md`) |
| `INCOHERENCIAS.md` | Registro global de incoherencias de todos los repositorios |
| `docker-compose.sistema.yml` | Sistema completo (17 contenedores) por imágenes de GHCR. **Generado**: no se edita a mano |
| `herramientas/unir_compose.py` | Genera el anterior a partir del compose de cada repositorio |
| `scripts/generar-env.ps1`, `scripts/levantar.ps1` | `.env` único con secretos aleatorios; levantar o bajar el sistema |
| `pruebas/` | e2e, sonda cruzada y colección Postman |
| `documentacion/FLUJO_PRESENTACION.md` | Guion de la demo |

## Cómo levantarlo

**Requisitos:** Docker con Compose v2 y PowerShell 7 (`pwsh`; en Windows sirve también la 5.1).

```powershell
pwsh -File scripts/generar-env.ps1    # una sola vez: el .env con secretos aleatorios (conserva los existentes)
pwsh -File scripts/levantar.ps1       # crea la red nurtricenter_net, descarga las imágenes y levanta todo
pwsh -File scripts/levantar.ps1 -Bajar
```

Cada imagen se fija con `<SERVICIO>_TAG` en `.env` (por defecto `latest`). Para actualizar un solo servicio:

```bash
docker compose -f docker-compose.sistema.yml pull catering_api && docker compose -f docker-compose.sistema.yml up -d catering_api
```

**Regenerar el compose** cuando cambia el `docker-compose.yml` de algún repositorio:

```bash
uv run --no-project --with pyyaml python herramientas/unir_compose.py .. nurtricenter-sistema-mod-6 docker-compose.sistema.yml
```

## Pruebas

```powershell
powershell -ExecutionPolicy Bypass -File pruebas/flujo-e2e.ps1   # Windows
pwsh -File pruebas/flujo-e2e.ps1                                # macOS y Linux (PowerShell 7)
```

El script recorre el flujo completo solo por el Gateway, en estos pasos:

| Paso | Qué comprueba |
|---|---|
| 0. Gateway y Service Discovery | `/health` 200 y los 7 servicios registrados en Consul |
| 1. Seguridad | Sin token 401; login de los cinco usuarios; paciente creando catálogo 403; cocina en `/contratos/api/contratos` 403 `ACCESO_DENEGADO` de la matriz; directo a ms-pacientes sin token 401; credenciales incorrectas 401 (o 429 si se superó el límite) |
| 2. Catálogo de servicios | Crea EVALUACION, ASESORAMIENTO y CATERING si faltan |
| 3. `paciente.registrado` | Registra un paciente y espera a que ms-contratos lo conozca (contrata ASESORAMIENTO) |
| 4. `plan_nutricional.creado` | Espera a que ms-plan-nutricional reciba `servicio.contratado` (ASESORAMIENTO): hasta entonces el plan responde 400 `ASESORAMIENTO_NO_HABILITADO` (I-P8) |
| 5. Saga de catering | Contrata CATERING (nace `PENDIENTE_CONFIRMACION`, sin factura), ms-catering crea el calendario y vincula el plan, el contrato pasa a `ACTIVO` con factura |
| 6. `paquetes.listos` | Orden, paquete, porción, envasado y entrega a logística; ms-logistica lo registra |
| 7. `entrega.confirmada` | Repartidor sin vínculo 403; el admin lo vincula; ruta, inicio y confirmación con foto; la entrega aparece `ENTREGADA` en el historial `/pacientes/api/pacientes/{id}/entregas` y en el inbox de ms-pacientes; la evidencia sin token 401 y con token 200 (S5) |
| 8. `evaluacion.registrada` | Un segundo paciente sin asesoramiento: el plan responde 400 `ASESORAMIENTO_NO_HABILITADO`; consulta inicial, evaluación y control adicional facturado |
| 9. Pertenencia (S4) | Solo el admin vincula (nutricionista 403); el paciente vinculado lee su registro, su evolución, sus entregas, facturas, calendario y planes (200) y no los de otro paciente (403); listar pacientes 403 |
| 10. Correlación (H3) | El mismo `X-Correlation-Id` vuelve del gateway y de ms-catering; uno inválido se reemplaza, también en un 401 |

Sonda cruzada del estándar de respuestas (D2, D2.1, A5): envía las mismas entradas inválidas a los seis servicios y al Gateway. Comprueba que un id mal formado dé 400 `ID_INVALIDO`, un id inexistente 400 `*_NO_ENCONTRADO`, un recurso ajeno 403 `ACCESO_DENEGADO`, un cuerpo ilegible 400 `SOLICITUD_INVALIDA`, un Content-Type no soportado 415 y un path inexistente 404, siempre con `{codigo, mensaje}` y sin ningún 5xx. Imprime solo los casos que fallan:

```powershell
powershell -ExecutionPolicy Bypass -File pruebas/sonda-cruzada.ps1
```

El e2e y la sonda toman las claves demo de `CLAVE_<USUARIO>` (variable de entorno o `.env`, `pruebas/secretos.ps1`).

Colección `pruebas/postman/NUR-TRICENTER-Defensa` con newman, con el entorno `local.postman_environment.json` que
escribe `generar-env.ps1` (no versionado; `NUR-TRICENTER-Local.postman_environment.json` es la plantilla versionada,
sin claves). En Postman se importa ese entorno local. Sigue el mismo flujo que el e2e: la carpeta 02 espera el
asesoramiento antes del plan (4.1), incluye el plan sin asesoramiento → 400 `ASESORAMIENTO_NO_HABILITADO` (8.2c) y el
historial de entregas del paciente (7.8); la 03 muestra la pertenencia del paciente sobre sus entregas. La carpeta
`05 · Transactional Outbox` es manual (hay que detener RabbitMQ), así que la corrida automática la deja afuera:

```powershell
cd pruebas/postman
npx -y newman@6 run NUR-TRICENTER-Defensa.postman_collection.json -e local.postman_environment.json `
  --folder "00 · Infraestructura viva (Bloque 3)" --folder "01 · Seguridad (Bloque 4)" `
  --folder "02 · Flujo de negocio por eventos (Bloque 5)" --folder "03 · Extra: el paciente modifica su calendario (Luis)" `
  --folder "04 · Extra: incidencia de entrega → día de reposición (Elvis y Luis)" --folder "06 · Consultas para mostrar en vivo"
```
