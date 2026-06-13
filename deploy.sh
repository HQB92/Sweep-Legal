#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
cd "$ROOT"

BUCKET="${SWEEP_LEGAL_BUCKET:-sweep-mac-legal-689703579141}"
REGION="${AWS_REGION:-us-east-1}"
STATE_FILE="$ROOT/.aws-deploy-state"

echo "→ Bucket: s3://$BUCKET ($REGION)"

if ! aws s3api head-bucket --bucket "$BUCKET" 2>/dev/null; then
  echo "→ Creando bucket…"
  if [[ "$REGION" == "us-east-1" ]]; then
    aws s3api create-bucket --bucket "$BUCKET" --region "$REGION"
  else
    aws s3api create-bucket --bucket "$BUCKET" --region "$REGION" \
      --create-bucket-configuration "LocationConstraint=$REGION"
  fi
fi

echo "→ Habilitando sitio estático…"
aws s3 website "s3://$BUCKET" \
  --index-document index.html \
  --error-document index.html

echo "→ Permisos de lectura pública…"
aws s3api put-public-access-block \
  --bucket "$BUCKET" \
  --public-access-block-configuration \
  "BlockPublicAcls=false,IgnorePublicAcls=false,BlockPublicPolicy=false,RestrictPublicBuckets=false"

POLICY_FILE="$(mktemp)"
cat > "$POLICY_FILE" <<EOF
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Sid": "PublicReadGetObject",
      "Effect": "Allow",
      "Principal": "*",
      "Action": "s3:GetObject",
      "Resource": "arn:aws:s3:::${BUCKET}/*"
    }
  ]
}
EOF
aws s3api put-bucket-policy --bucket "$BUCKET" --policy "file://$POLICY_FILE"
rm -f "$POLICY_FILE"

echo "→ Subiendo archivos…"
aws s3 sync "$ROOT" "s3://$BUCKET" \
  --delete \
  --exclude ".git/*" \
  --exclude ".DS_Store" \
  --exclude "README.md" \
  --exclude "deploy.sh" \
  --exclude ".gitignore" \
  --exclude "urls.txt" \
  --exclude ".aws-deploy-state"

HTTP_BASE="http://${BUCKET}.s3-website-${REGION}.amazonaws.com"
HTTPS_BASE=""

if [[ -f "$STATE_FILE" ]]; then
  # shellcheck disable=SC1090
  source "$STATE_FILE"
fi

if [[ -z "${CF_DOMAIN:-}" ]]; then
  echo "→ Creando distribución CloudFront (HTTPS)…"
  ORIGIN_DOMAIN="${BUCKET}.s3-website-${REGION}.amazonaws.com"
  CF_CONFIG="$(mktemp)"
  cat > "$CF_CONFIG" <<EOF
{
  "CallerReference": "sweep-legal-$(date +%s)",
  "Comment": "Sweep legal pages",
  "Enabled": true,
  "DefaultRootObject": "index.html",
  "Origins": {
    "Quantity": 1,
    "Items": [
      {
        "Id": "s3-website",
        "DomainName": "${ORIGIN_DOMAIN}",
        "CustomOriginConfig": {
          "HTTPPort": 80,
          "HTTPSPort": 443,
          "OriginProtocolPolicy": "http-only",
          "OriginSslProtocols": {
            "Quantity": 1,
            "Items": ["TLSv1.2"]
          }
        }
      }
    ]
  },
  "DefaultCacheBehavior": {
    "TargetOriginId": "s3-website",
    "ViewerProtocolPolicy": "redirect-to-https",
    "AllowedMethods": {
      "Quantity": 2,
      "Items": ["GET", "HEAD"],
      "CachedMethods": {
        "Quantity": 2,
        "Items": ["GET", "HEAD"]
      }
    },
    "ForwardedValues": {
      "QueryString": false,
      "Cookies": { "Forward": "none" }
    },
    "MinTTL": 0,
    "DefaultTTL": 3600,
    "MaxTTL": 86400,
    "Compress": true
  },
  "PriceClass": "PriceClass_100"
}
EOF
  CF_OUT="$(aws cloudfront create-distribution --distribution-config "file://$CF_CONFIG")"
  rm -f "$CF_CONFIG"
  CF_DOMAIN="$(echo "$CF_OUT" | python3 -c "import sys,json; print(json.load(sys.stdin)['Distribution']['DomainName'])")"
  CF_ID="$(echo "$CF_OUT" | python3 -c "import sys,json; print(json.load(sys.stdin)['Distribution']['Id'])")"
  cat > "$STATE_FILE" <<EOF
CF_DOMAIN="$CF_DOMAIN"
CF_ID="$CF_ID"
EOF
  echo "   CloudFront ID: $CF_ID"
  echo "   Esperando propagación (~30s)…"
  sleep 30
else
  echo "→ Invalidando caché CloudFront ($CF_ID)…"
  aws cloudfront create-invalidation \
    --distribution-id "$CF_ID" \
    --paths "/*" >/dev/null
fi

HTTPS_BASE="https://${CF_DOMAIN}"

PRIVACY_ES="${HTTPS_BASE}/es/privacidad.html"
PRIVACY_EN="${HTTPS_BASE}/en/privacy.html"
SUPPORT_ES="${HTTPS_BASE}/es/soporte.html"
SUPPORT_EN="${HTTPS_BASE}/en/support.html"

cat > "$ROOT/urls.txt" <<EOF
# Sweep Legal — URLs públicas
# Generado: $(date -u +"%Y-%m-%dT%H:%M:%SZ")

HTTPS base: ${HTTPS_BASE}
HTTP  base:  ${HTTP_BASE}

App Store Connect (recomendado HTTPS):
  Política de privacidad (ES): ${PRIVACY_ES}
  Privacy Policy (EN):         ${PRIVACY_EN}
  Soporte (ES, mailto):          ${SUPPORT_ES}

Extra:
  Support (EN):                ${SUPPORT_EN}
EOF

echo ""
echo "✓ Despliegue listo"
echo ""
echo "  Política (ES): ${PRIVACY_ES}"
echo "  Privacy (EN):  ${PRIVACY_EN}"
echo "  Soporte (ES):  ${SUPPORT_ES}"
echo ""
echo "  URLs guardadas en urls.txt"
