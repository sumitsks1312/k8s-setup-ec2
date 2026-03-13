#!/bin/bash
set -e

echo "==== Disabling Swap ===="
sudo swapoff -a
sudo sed -i '/swap/d' /etc/fstab

echo "==== Installing Prerequisite Packages ===="
sudo apt-get update
sudo apt-get install -y apt-transport-https ca-certificates curl gnupg lsb-release

echo "==== Setting Up Docker Repository for containerd ===="
sudo mkdir -p /etc/apt/keyrings
curl -fsSL https://download.docker.com/linux/ubuntu/gpg | sudo gpg --dearmor -o /etc/apt/keyrings/docker.gpg

echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.gpg] \
https://download.docker.com/linux/ubuntu $(lsb_release -cs) stable" \
| sudo tee /etc/apt/sources.list.d/docker.list > /dev/null

echo "==== Installing containerd ===="
sudo apt-get update
sudo apt-get install -y containerd.io

echo "==== Configuring containerd ===="
sudo containerd config default | sudo tee /etc/containerd/config.toml > /dev/null
sudo sed -i 's/SystemdCgroup = false/SystemdCgroup = true/' /etc/containerd/config.toml

sudo systemctl restart containerd
sudo systemctl enable containerd

echo "==== Loading Kernel Modules ===="
cat <<EOF | sudo tee /etc/modules-load.d/k8s.conf
overlay
br_netfilter
EOF

sudo modprobe overlay
sudo modprobe br_netfilter

echo "==== Updating Sysctl Settings for Kubernetes ===="
cat <<EOF | sudo tee /etc/sysctl.d/k8s.conf
net.bridge.bridge-nf-call-iptables = 1
net.bridge.bridge-nf-call-ip6tables = 1
net.ipv4.ip_forward = 1
EOF

sudo sysctl --system

echo "==== Adding Kubernetes APT Repository (v1.30) ===="
sudo mkdir -p /etc/apt/keyrings
curl -fsSL https://pkgs.k8s.io/core:/stable:/v1.30/deb/Release.key \
  | sudo gpg --dearmor -o /etc/apt/keyrings/kubernetes.gpg

echo "deb [signed-by=/etc/apt/keyrings/kubernetes.gpg] \
https://pkgs.k8s.io/core:/stable:/v1.30/deb/ /" \
| sudo tee /etc/apt/sources.list.d/kubernetes.list > /dev/null

echo "==== Installing Kubernetes Components ===="
sudo apt-get update
sudo apt-get install -y kubelet kubeadm kubectl
sudo apt-mark hold kubelet kubeadm kubectl

echo "==== Running kubeadm init ===="
sudo kubeadm init --pod-network-cidr=10.0.0.0/16

echo "==== Configuring kubectl for current user ===="
mkdir -p $HOME/.kube
sudo cp -i /etc/kubernetes/admin.conf $HOME/.kube/config
sudo chown $(id -u):$(id -g) $HOME/.kube/config

echo "==== Waiting for Kubernetes API to stabilize (20 seconds) ===="
sleep 20

echo "==== Installing Cilium CLI ===="
CLI_VERSION=$(curl -s https://raw.githubusercontent.com/cilium/cilium-cli/main/stable.txt)
curl -L --remote-name-all https://github.com/cilium/cilium-cli/releases/download/${CLI_VERSION}/cilium-linux-amd64.tar.gz
sudo tar xzvf cilium-linux-amd64.tar.gz -C /usr/local/bin
rm cilium-linux-amd64.tar.gz

echo "==== Installing Cilium CNI ===="
cilium install

echo "==== Starting Helm Installation ===="
echo "==== Downloading Helm installation script ===="
curl -fsSL -o get_helm.sh https://raw.githubusercontent.com/helm/helm/main/scripts/get-helm-3

echo "==== Setting permissions and executing script ===="
chmod 700 get_helm.sh
./get_helm.sh

echo "==== Verifying Helm installation ===="
helm version

echo "==== Cleaning up temporary files ===="
rm get_helm.sh

echo "==== Helm Installation Complete! ===="

echo "==== Installing Envoy Gateway via Helm (OCI) ===="
helm install eg oci://docker.io/envoyproxy/gateway-helm \
  --version v1.7.0 \
  -n envoy-gateway-system \
  --create-namespace

echo "==== Generating SSH Key for GitHub ===="
ssh-keygen -t ed25519 -C "sumit.sks1312@gmail.com" -f "$HOME/.ssh/id_ed25519" -N ""
echo "==== SSH Public Key (add this to GitHub) ===="
cat "$HOME/.ssh/id_ed25519.pub"

echo "==== Master Node Setup Complete! ===="
echo "Use the kubeadm join command shown above to add worker nodes."
