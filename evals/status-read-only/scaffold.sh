#!/bin/bash
# Builds the stand project in the empty eval workspace (the current directory).
set -euo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
cp -R "$here/../fixture/project/." .
mv _flexq .flexq
mv .flexq/_gitignore .flexq/.gitignore
