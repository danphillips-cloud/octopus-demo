#!/usr/bin/env bash
# Octopus "Run an AWS CLI Script" step body (paste inline, Bash).
# Needs: a referenced package named "photodrop", and project variables
# S3.BucketName and S3.Region. AWS credentials come from the step's AWS account.
set -euo pipefail

SITE=$(get_octopusvariable "Octopus.Action.Package[photodrop].ExtractedPath")
ENVIRONMENT=$(get_octopusvariable "Octopus.Environment.Name")
VERSION=$(get_octopusvariable "Octopus.Release.Number")
BUCKET=$(get_octopusvariable "S3.BucketName")
REGION=$(get_octopusvariable "S3.Region")
PREFIX=$(echo "$ENVIRONMENT" | tr '[:upper:]' '[:lower:]')

# Stamp the environment and release number into the page
sed -i "s/__ENVIRONMENT__/${ENVIRONMENT}/g; s/__VERSION__/${VERSION}/g" "$SITE/index.html"

# Each environment gets its own folder in the same bucket
aws s3 sync "$SITE" "s3://${BUCKET}/${PREFIX}/" --delete

URL="http://${BUCKET}.s3-website-${REGION}.amazonaws.com/${PREFIX}/"
echo "Deployed ${VERSION} to ${ENVIRONMENT}: ${URL}"
set_octopusvariable "SiteUrl" "$URL"
