# Proyecto Cloud NS — Arquitectura de 3 capas en AWS

Evaluación Final Transversal · Soluciones Cloud (CCY0010) · AWS Academy Learner Lab (us-east-1)

Sitio web desplegado en AWS con una arquitectura de 3 capas de alta disponibilidad: capa web (EC2 + Auto Scaling + Application Load Balancer), capa de datos (RDS MySQL Multi-AZ en subredes privadas) y almacenamiento de recursos estáticos (Amazon S3).

![Diagrama de arquitectura](docs/arquitectura-ns.png)

## Contenido del repositorio

| Ruta | Descripción |
|---|---|
| `app/user-data.sh` | Script de arranque de la plantilla `lt-web-ns`: instala Apache + PHP, obtiene el endpoint y la contraseña de RDS desde Secrets Manager y publica la aplicación `index.php` |
| `static/logo-ns.png`, `static/styles.css` | Recursos estáticos que se sirven desde el bucket `eft-static-ns` |
| `docs/arquitectura-ns.png` | Diagrama de la arquitectura |
| `docs/Informe-EFT-NS.pdf` | Informe técnico |

## Arquitectura

| Capa | Recursos (Name Tag) | Configuración |
|---|---|---|
| Red | `ns-vpc`, `ns-igw`, `ns-subnet-public1/2`, `ns-subnet-private1/2`, `ns-rtb-*` | VPC 10.0.0.0/16 en us-east-1a y us-east-1b; subredes públicas con ruta al IGW y privadas solo con ruta local |
| Seguridad | `alb-sg-ns`, `web-sg-ns`, `db-sg-ns` | Internet → ALB (80) → EC2 (80) → RDS (3306); sin SSH; contraseña de la base en Secrets Manager |
| Cómputo | `lt-web-ns`, `asg-web-ns`, `web-ns` | Amazon Linux 2023 t3.micro; mínimo 2 / máximo 4 instancias; escalado por CPU al 50 % |
| Balanceo | `alb-ns`, `tg-web-ns` | ALB expuesto a Internet en las 2 subredes públicas; health check `/health.html` |
| Datos | `db-ns`, `db-subnetgroup-ns` | RDS MySQL 8.4 db.t3.micro Multi-AZ, cifrado, backups automáticos de 7 días, sin acceso público |
| Almacenamiento | `eft-static-ns` | Lectura pública solo de objetos (`s3:GetObject`), ACL bloqueadas, versionado activo |

## Cómo se despliega

1. Crear la red, los grupos de seguridad, el bucket S3 (subir `static/`) y la base RDS `db-ns` con credenciales administradas por Secrets Manager.
2. Crear la plantilla de lanzamiento con Amazon Linux 2023, el perfil `LabInstanceProfile`, IP pública, el grupo `web-sg-ns` y el contenido de `app/user-data.sh` como datos de usuario.
3. Crear el grupo de destino, el ALB y el Auto Scaling Group en las subredes públicas.
4. Abrir la URL del ALB por HTTP: la página muestra la instancia y la zona que respondieron y registra cada visita en RDS.

Autor: Nicolas Saldivia
