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

echo "Cleaning any existing pandas-dev containers"
docker rm -f pandas-dev1
docker rm -f pandas-dev2
docker rm -f pandas-dev3

mkdir -p clone1
cd clone1

echo "Creating first clone of pandas"
[ -d pandas ] || git clone https://github.com/pandas-dev/pandas.git
cd pandas
echo "Building dev container for pandas (first clone)"
# No commit is pinned and no Dockerfile is needed: the pandas-dev conda env is built
# from the repo's own environment.yml inside a generic python:3.12 image, so we are
# never blocked by the presence (or absence) of a Dockerfile at a given commit.
docker run -t -d --name pandas-dev1 -v ${PWD}:/home/pandas python:3.12
docker cp "$SCRIPT_DIR/setup_pandas_to_run_in_container.sh" pandas-dev1:/root/setup.sh
docker exec pandas-dev1 chmod +x /root/setup.sh
docker exec -w /home/pandas pandas-dev1 /root/setup.sh
echo "Done with first clone"

echo "Creating second clone of pandas"
cd ../..
mkdir -p clone2
[ -d clone2/pandas ] || cp -r clone1/pandas clone2/pandas
cd clone2/pandas
echo "Building dev container for pandas (second clone)"
docker run -t -d --name pandas-dev2 -v ${PWD}:/home/pandas python:3.12
docker cp "$SCRIPT_DIR/setup_pandas_to_run_in_container.sh" pandas-dev2:/root/setup.sh
docker exec pandas-dev2 chmod +x /root/setup.sh
docker exec -w /home/pandas pandas-dev2 /root/setup.sh
echo "Done with second clone"

echo "Creating third clone of pandas"
cd ../..
mkdir -p clone3
[ -d clone3/pandas ] || cp -r clone1/pandas clone3/pandas
cd clone3/pandas
echo "Building dev container for pandas (third clone)"
docker run -t -d --name pandas-dev3 -v ${PWD}:/home/pandas python:3.12
docker cp "$SCRIPT_DIR/setup_pandas_to_run_in_container.sh" pandas-dev3:/root/setup.sh
docker exec pandas-dev3 chmod +x /root/setup.sh
docker exec -w /home/pandas pandas-dev3 /root/setup.sh
echo "Done with third clone"

cd "$REPO_DIR"
