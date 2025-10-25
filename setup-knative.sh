#!/bin/bash

set -e

CLUSTER_NAME="knative"
IMAGE_NAME="hello-native-local"
FAKE_REGISTRY="kind.local"
PORT=30641

echo "🔧 Creating Kind cluster with port mapping..."
cat <<EOF > kind-config.yaml
kind: Cluster
apiVersion: kind.x-k8s.io/v1alpha4
nodes:
  - role: control-plane
    extraPortMappings:
      - containerPort: ${PORT}
        hostPort: ${PORT}
        protocol: TCP
EOF

kind delete cluster --name ${CLUSTER_NAME}
kind create cluster --name ${CLUSTER_NAME} --config kind-config.yaml

echo "🚀 Installing Knative Serving..."
kubectl apply -f https://github.com/knative/serving/releases/latest/download/serving-crds.yaml
kubectl apply -f https://github.com/knative/serving/releases/latest/download/serving-core.yaml

echo "🌐 Installing Kourier ingress..."
kubectl apply -f https://github.com/knative/net-kourier/releases/latest/download/kourier.yaml
kubectl patch configmap/config-network \
  -n knative-serving \
  --type merge \
  -p '{"data":{"ingress-class":"kourier.ingress.networking.knative.dev"}}'

kubectl patch svc kourier -n kourier-system --type='merge' -p '
spec:
  ports:
    - name: http2
      port: 80
      nodePort: 30641
      protocol: TCP
      targetPort: 8080
  type: NodePort
'


echo "🌍 Patching domain for 127.0.0.1.sslip.io..."
kubectl patch configmap/config-domain \
  -n knative-serving \
  --type merge \
  -p '{"data": {"127.0.0.1.sslip.io": ""}}'

echo "🔒 Patching registry skipping digest resolution..."
kubectl patch configmap/config-deployment \
  -n knative-serving \
  --type merge \
  -p '{"data":{"registries-skipping-tag-resolution":"kind.local,ko.local,docker.io"}}'

echo "🐳 Building and loading Docker image..."
docker build -t ${IMAGE_NAME} .
docker tag ${IMAGE_NAME} ${FAKE_REGISTRY}/${IMAGE_NAME}
kind load docker-image ${FAKE_REGISTRY}/${IMAGE_NAME} --name ${CLUSTER_NAME}

echo "📦 Deploying Knative service..."
cat <<EOF > hello-native.yaml
apiVersion: serving.knative.dev/v1
kind: Service
metadata:
  name: ${IMAGE_NAME}
  namespace: default
spec:
  template:
    spec:
      containers:
        - image: ${FAKE_REGISTRY}/${IMAGE_NAME}
          imagePullPolicy: IfNotPresent
          ports:
             - containerPort: 8080
EOF

kubectl wait --for=condition=Ready pods --all -n knative-serving --timeout=200s

kubectl apply -f hello-native.yaml

echo "⏳ Waiting for service to become ready..."
kubectl wait ksvc ${IMAGE_NAME} --for=condition=Ready --timeout=90s

echo "✅ Setup complete!"
echo "Test your service with:"
echo "curl -H \"Host: ${IMAGE_NAME}.default.127.0.0.1.sslip.io\" http://localhost:${PORT}/hello"
