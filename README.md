# Sweep-Legal

Páginas estáticas de **política de privacidad** y **soporte** para la app [Sweep](../Sweep) (macOS).

Hosting: **AWS S3** (sitio estático) + **CloudFront** (HTTPS para App Store Connect).

## URLs públicas (App Store Connect)

Tras `./deploy.sh`, las URLs quedan en `urls.txt` y aquí:

| Uso | Español | English |
|-----|---------|---------|
| Política de privacidad | `…/es/privacidad.html` | `…/en/privacy.html` |
| Soporte (mailto) | `…/es/soporte.html` | `…/en/support.html` |

**Correo de soporte:** [themaddur@gmail.com](mailto:themaddur@gmail.com)

## Desarrollo local

Abre `index.html` en el navegador o:

```bash
python3 -m http.server 8080
```

## Despliegue

Requisitos: AWS CLI configurado (`aws sts get-caller-identity`).

```bash
./deploy.sh
```

El script crea/actualiza el bucket S3, sube los archivos y configura CloudFront si hace falta.

## Estructura

```
es/privacidad.html   Política (español)
en/privacy.html      Privacy Policy (English)
es/soporte.html      Soporte con mailto
en/support.html      Support with mailto
```
