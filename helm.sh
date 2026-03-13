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