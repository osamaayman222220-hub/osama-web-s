#!/usr/bin/env bash
# ============================================================
# CareNest - Deploy Edge Functions to Supabase
# Project Ref: tfolrgauojmbeofartaq
# ============================================================

set -euo pipefail

PROJECT_REF="tfolrgauojmbeofartaq"

echo "=========================================================="
echo "Starting Edge Functions Deployment for CareNest ($PROJECT_REF)"
echo "=========================================================="

FUNCTIONS=(
  "save-national-id"
  "get-national-id"
  "verify-visit-code"
  "excel-sync"
  "export-carenest-data"
)

for fn in "${FUNCTIONS[@]}"; do
  echo "🚀 Deploying function: $fn..."
  case "$fn" in
    excel-sync|export-carenest-data)
      # These endpoints authenticate with their own server-side webhook/export token.
      supabase functions deploy "$fn" --project-ref "$PROJECT_REF" --no-verify-jwt
      ;;
    *)
      # User-facing functions must require and validate a Supabase JWT.
      supabase functions deploy "$fn" --project-ref "$PROJECT_REF"
      ;;
  esac
  echo "✅ Deployed: $fn successfully."
  echo "----------------------------------------------------------"
done

echo "🎉 All Edge Functions deployed successfully!"
