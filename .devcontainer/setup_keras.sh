#!/bin/bash

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_DIR="$(dirname "$SCRIPT_DIR")"
PARENT_DIR="$(dirname "$REPO_DIR")"

echo "Creating directory for clones"
cd "$PARENT_DIR"
# -p: the pool lives inside this devcontainer at /workspaces/clones and persists
# across re-runs (shutdownAction is "none"), so a bare mkdir would fail here.
sudo mkdir -p clones
sudo chown vscode:vscode clones/
cd clones

echo "Cleaning any existing keras-dev containers"
docker rm -f keras-dev1
docker rm -f keras-dev2
docker rm -f keras-dev3

mkdir -p clone1
cd clone1

echo "Creating first clone of keras"
[ -d keras ] || git clone https://github.com/keras-team/keras.git
cd keras
echo "Building dev container for keras (first clone)"
docker run -t -d --name keras-dev1 -v ${PWD}:/home/keras python:3.12
docker exec -w /home/keras keras-dev1 pip install -r requirements.txt
# Testora's DockerExecutor has no per-run `pip install -e .` branch (unlike
# PatchGuru-dev's), so the checkout must be installed editable here for
# `import keras` to resolve to the repo rather than to a released wheel.
docker exec -w /home/keras keras-dev1 pip install -e ./
docker exec -w /home/keras keras-dev1 pip install coverage
echo "Done with first clone"

echo "Creating second clone of keras"
cd ../..
mkdir -p clone2
[ -d clone2/keras ] || cp -r clone1/keras clone2/keras
cd clone2/keras
echo "Building dev container for keras (second clone)"
docker run -t -d --name keras-dev2 -v ${PWD}:/home/keras python:3.12
docker exec -w /home/keras keras-dev2 pip install -r requirements.txt
docker exec -w /home/keras keras-dev2 pip install -e ./
docker exec -w /home/keras keras-dev2 pip install coverage
echo "Done with second clone"

echo "Creating third clone of keras"
cd ../..
mkdir -p clone3
[ -d clone3/keras ] || cp -r clone1/keras clone3/keras
cd clone3/keras
echo "Building dev container for keras (third clone)"
docker run -t -d --name keras-dev3 -v ${PWD}:/home/keras python:3.12
docker exec -w /home/keras keras-dev3 pip install -r requirements.txt
docker exec -w /home/keras keras-dev3 pip install -e ./
docker exec -w /home/keras keras-dev3 pip install coverage
echo "Done with third clone"

cd "$REPO_DIR"
