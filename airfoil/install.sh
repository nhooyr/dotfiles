#!/bin/sh
set -eu
cd -- "$(dirname "$0")"
PATH="$PWD/../bin:$PATH"

dotln ./airfoil-up.sh ~/.local/bin/airfoil-up.sh
dotln ./airfoil-down.sh ~/.local/bin/airfoil-down.sh
