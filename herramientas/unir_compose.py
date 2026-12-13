"""Une el compose de infraestructura y los 6 de servicio en uno solo que usa imágenes de GHCR."""
import sys, yaml
from pathlib import Path

# Uso: uv run --no-project --with pyyaml python herramientas/unir_compose.py <carpeta con los repos *-mod-6> <org> <salida>
base, org, salida = Path(sys.argv[1]), sys.argv[2], Path(sys.argv[3])
fuentes = {  # repo -> archivo compose dentro del repo
    "ms-api-gateway": "docker-compose.yml",
    "ms-pacientes-evaluacion": "docker-compose.yml",
    "ms-plan-nutricional": "ms-plan-nutricional-docker-compose.yml",
    "ms-contratos-facturacion": "docker-compose.yml",
    "ms-catering": "docker-compose.yml",
    "ms-produccion-alimentos": "docker-compose.yml",
    "ms-logistica-entrega": "docker-compose.yml",
}
modelo = {"name": "nurtricenter", "services": {}, "volumes": {}, "networks": {}}
for repo, archivo in fuentes.items():
    doc = yaml.safe_load((base / f"{repo}-mod-6" / archivo).read_text(encoding="utf-8"))
    var = repo.removeprefix("ms-").replace("-", "_").upper() + "_TAG"
    for nombre, svc in doc["services"].items():
        if nombre in modelo["services"]:
            sys.exit(f"servicio repetido: {nombre}")
        if svc.pop("build", None) is not None:  # imagen propia del repo: se publica en GHCR
            svc["image"] = f"ghcr.io/{org}/{repo}-mod-6:${{{var}:-latest}}"
        modelo["services"][nombre] = svc
    modelo["volumes"].update(doc.get("volumes") or {})
    modelo["networks"].update(doc.get("networks") or {})
modelo["networks"] = {"nurtricenter_net": {"external": True, "name": "nurtricenter_net"}}

cabecera = f"""# Sistema completo NUR-TRICENTER (infraestructura + gateway + 6 microservicios) por imágenes de GHCR.
# GENERADO por herramientas/unir_compose.py desde el compose de cada repo *-mod-6: si cambia el de un
# servicio, se regenera. Cada imagen se fija con <SERVICIO>_TAG en .env (por defecto latest).
# Secretos (S6): sin valores por defecto; salen de .env (pwsh scripts/generar-env.ps1).
#
#   docker network create nurtricenter_net   (una sola vez; scripts/levantar.ps1 lo hace)
#   docker compose -f docker-compose.sistema.yml pull && docker compose -f docker-compose.sistema.yml up -d
#   Un solo servicio:  docker compose -f docker-compose.sistema.yml pull catering_api && ... up -d catering_api
"""
texto = yaml.safe_dump(modelo, sort_keys=False, allow_unicode=True, width=120)
# En este repo los secretos salen del .env único que escribe generar-env.ps1, no del .env.example de cada servicio.
texto = texto.replace("(ver .env.example)", "(generarlo con scripts/generar-env.ps1)")
salida.write_text(cabecera + texto, encoding="utf-8")
