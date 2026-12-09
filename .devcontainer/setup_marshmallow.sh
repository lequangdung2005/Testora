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

echo "Cleaning any existing marshmallow-dev containers"
docker rm -f marshmallow-dev1
docker rm -f marshmallow-dev2
docker rm -f marshmallow-dev3

mkdir -p clone1
cd clone1

echo "Creating first clone of marshmallow"
[ -d marshmallow ] || git clone https://github.com/marshmallow-code/marshmallow.git
cd marshmallow
echo "Building dev container for marshmallow (first clone)"
docker run -t -d --name marshmallow-dev1 -v ${PWD}:/home/marshmallow python:3.12
docker exec -w /home/marshmallow marshmallow-dev1 pip install -e '.[dev]'
docker exec -w /home/marshmallow marshmallow-dev1 pip install coverage pytest packaging setuptools
echo "Done with first clone"

#####
echo "Creating second clone of marshmallow"
cd ../..
mkdir -p clone2
[ -d clone2/marshmallow ] || cp -r clone1/marshmallow clone2/marshmallow
cd clone2/marshmallow
echo "Building dev container for marshmallow (second clone)"
docker run -t -d --name marshmallow-dev2 -v ${PWD}:/home/marshmallow python:3.12
docker exec -w /home/marshmallow marshmallow-dev2 pip install -e '.[dev]'
docker exec -w /home/marshmallow marshmallow-dev2 pip install coverage pytest packaging setuptools
echo "Done with second clone"

echo "Creating third clone of marshmallow"
cd ../..
mkdir -p clone3
[ -d clone3/marshmallow ] || cp -r clone1/marshmallow clone3/marshmallow
cd clone3/marshmallow
echo "Building dev container for marshmallow (third clone)"
docker run -t -d --name marshmallow-dev3 -v ${PWD}:/home/marshmallow python:3.12
docker exec -w /home/marshmallow marshmallow-dev3 pip install -e '.[dev]'
docker exec -w /home/marshmallow marshmallow-dev3 pip install coverage pytest packaging setuptools
echo "Done with third clone"

cd "$REPO_DIR"
