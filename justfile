# justfile

usage := "Steps to run Kubernetes the Hard Way on VirtualBox VMs.

Tasks under the 'init' group must be run locally.
Tasks under the 'controlplane' group must be run on every control plane node.
Tasks under the 'worker' group must be run on every worker node.
"

# show this message
help:
  @echo "{{usage}}"
  @just --list --unsorted

# remove config generated and VMs
clean:
  -rm -r certs/
  -rm -r kubeconfigs/
  -rm encryption-config.yaml
  -vagrant destroy -f

# remove files downloaded
clean-cache:
  -rm -rf downloads/
  -rm -rf kubernetes-the-hard-way/

# Run all the tasks under group 'init'.
init: vm download ca certificates kubeconfigs encrypt-config config-kubectl

# Run all the tasks under group 'controlplane'.
controlplane: install-clients pod-routes etcd kube-apiserver kube-controller-manager kube-scheduler rbac-kubelet

# Run all the tasks under group 'worker'.
worker: cni pod-routes containerd kubelet kube-proxy


# Start VirtualBox VMs.
[group('init')]
vm:
  vagrant up --parallel

_clone-kelseyhightower:
  [ -d kubernetes-the-hard-way ] || \
  git clone --depth 1 \
    https://github.com/kelseyhightower/kubernetes-the-hard-way.git
  
_ubi-downloads:
  #!/usr/bin/env -S bash -x
  cd downloads/client
  [ -f etcdctl ] || \
    ubi --project etcd-io/etcd --tag v3.6.0-rc.3 --exe etcdctl --in .

  cd - ; cd downloads/controller
  [ -f etcd ] || \
    ubi --project etcd-io/etcd --tag v3.6.0-rc.3 --exe etcd --in .

  cd - ; cd downloads/worker
  [ -f containerd ] || \
    ubi --project containerd/containerd --tag v2.1.0-beta.0 --extract-all --in .
  [ -f crictl ] || \
    ubi --project kubernetes-sigs/cri-tools --tag v1.32.0 --extract-all --in .
  [ -f runc ] || \
    ubi --project opencontainers/runc --tag v1.3.0-rc.1 --in . \
      --matching-regex runc.amd64

  cd - ; cd downloads/cni-plugins
  [ -f bridge ] || \
    ubi --project containernetworking/plugins --tag v1.6.2 --extract-all --in .

_wget url dest:
  cd "{{dest}}" ; wget --continue --progress=none "{{url}}" 

_pre-download:
  mkdir -p downloads/{client,cni-plugins,controller,worker}

[parallel]
_download-parallel: \
    _clone-kelseyhightower \
    (_wget "https://dl.k8s.io/v1.32.3/bin/linux/amd64/kubectl" "downloads/client") \
    (_wget "https://dl.k8s.io/v1.32.3/bin/linux/amd64/kube-apiserver" "downloads/controller") \
    (_wget "https://dl.k8s.io/v1.32.3/bin/linux/amd64/kube-controller-manager" "downloads/controller") \
    (_wget "https://dl.k8s.io/v1.32.3/bin/linux/amd64/kube-scheduler" "downloads/controller") \
    (_wget "https://dl.k8s.io/v1.32.3/bin/linux/amd64/kube-proxy" "downloads/worker") \
    (_wget "https://dl.k8s.io/v1.32.3/bin/linux/amd64/kubelet" "downloads/worker") \
    _ubi-downloads

_post-download:
  chmod +x downloads/{client,cni-plugins,controller,worker}/*

# download everything needed
[group('init')]
download: _pre-download _download-parallel _post-download


# generate CA certificates
[group('init')]
ca:
  sed -i 's/= server.kubernetes.local/= server-0.kubernetes.local/' \
    kubernetes-the-hard-way/ca.conf
  mkdir -p certs
  cd certs && \
  test -f ca.key || \
  openssl genrsa -out ca.key 4096

  cd certs && \
  test -f ca.crt || \
  openssl req -x509 -new -sha512 -noenc \
    -key ca.key -days 3653 \
    -config ../kubernetes-the-hard-way/ca.conf \
    -out ca.crt


[private]
[group('init')]
generate-cert name:
  cd certs && \
  ( test -f "{{name}}.key" || \
  openssl genrsa -out "{{name}}.key" 4096 )

  cd certs && \
  ( test -f "{{name}}.csr" || \
  openssl req -new -key "{{name}}.key" -sha256 \
    -config "../kubernetes-the-hard-way/ca.conf" -section {{name}} \
    -out "{{name}}.csr" )

  cd certs && \
  ( test -f "{{name}}.crt" || \
  openssl x509 -req -days 3653 -in "{{name}}.csr" \
    -copy_extensions copyall \
    -sha256 -CA "ca.crt" \
    -CAkey "ca.key" \
    -CAcreateserial \
    -out "{{name}}.crt" )


# generate kubernetes certificates
[group('init')]
[parallel]
certificates: \
      (generate-cert "admin") \
      (generate-cert "node-0") \
      (generate-cert "node-1") \
      (generate-cert "kube-proxy") \
      (generate-cert "kube-scheduler") \
      (generate-cert "kube-controller-manager") \
      (generate-cert "kube-api-server") \
      (generate-cert "service-accounts")


# generate a kubeconfig file
[private]
generate-kubeconfig name master user:
  #!/usr/bin/env -S bash -x
  mkdir -p kubeconfigs
  
  test -f kubeconfigs/{{name}} && exit

  kubectl config set-cluster kubernetes-the-hard-way \
    --certificate-authority=certs/ca.crt \
    --embed-certs=true \
    --server=https://{{master}}:6443 \
    --kubeconfig=kubeconfigs/{{name}}

  kubectl config set-credentials {{user}} \
    --client-certificate=certs/{{name}}.crt \
    --client-key=certs/{{name}}.key \
    --embed-certs=true \
    --kubeconfig=kubeconfigs/{{name}}

  kubectl config set-context default \
    --cluster=kubernetes-the-hard-way \
    --user={{user}} \
    --kubeconfig=kubeconfigs/{{name}}
  
  kubectl config use-context default \
    --kubeconfig=kubeconfigs/{{name}}


# generate all the kubeconfig files
[group('init')]
[parallel]
kubeconfigs: \
      (generate-kubeconfig "node-0" "server-0.kubernetes.local" "system:node:node-0") \
      (generate-kubeconfig "node-1" "server-0.kubernetes.local" "system:node:node-1") \
      (generate-kubeconfig "kube-proxy" "server-0.kubernetes.local" "system:kube-proxy") \
      (generate-kubeconfig "kube-controller-manager" "server-0.kubernetes.local" "system:kube-controller-manager") \
      (generate-kubeconfig "kube-scheduler" "server-0.kubernetes.local" "system:kube-scheduler") \
      (generate-kubeconfig "admin" "server-0.kubernetes.local" "admin")


# generate config for data encryption at rest
[group('init')]
encrypt-config:
  #!/usr/bin/env -S bash -x
  export ENCRYPTION_KEY=$(head -c 32 /dev/urandom | base64)
  envsubst < kubernetes-the-hard-way/configs/encryption-config.yaml > encryption-config.yaml


# configure kubectl to access the cluster
[group('init')]
config-kubectl:
  kubectl config set-cluster kubernetes-the-hard-way \
    --certificate-authority=certs/ca.crt \
    --embed-certs=true \
    --server=https://server-0.kubernetes.local:6443

  kubectl config set-credentials admin \
    --client-certificate=certs/admin.crt \
    --client-key=certs/admin.key

  kubectl config set-context kubernetes-the-hard-way \
    --cluster=kubernetes-the-hard-way \
    --user=admin

  kubectl config use-context kubernetes-the-hard-way



# install client utilities
[group('controlplane')]
install-clients:
  cp /vagrant/downloads/client/* /usr/local/bin

# configure a single-node etcd cluster (run at control plane)
[group('controlplane')]
etcd:
  #!/usr/bin/env -S bash -x
  install /vagrant/downloads/controller/etcd /usr/local/bin/
  install /vagrant/downloads/client/etcdctl /usr/local/bin/

  mkdir -p /etc/etcd
  mkdir -p -m 700 /var/lib/etcd

  install -m 600 /vagrant/certs/ca.crt /etc/etcd/
  install -m 600 /vagrant/certs/kube-api-server.key /etc/etcd/
  install -m 640 /vagrant/certs/kube-api-server.crt /etc/etcd/

  install kubernetes-the-hard-way/units/etcd.service /etc/systemd/system/
  systemctl daemon-reload
  systemctl enable etcd
  systemctl start etcd

  systemctl status --no-pager etcd
  etcdctl member list


# configure kube-apiserver (run at control plane)
[group('controlplane')]
kube-apiserver:
  #!/usr/bin/env -S bash -x
  cd /vagrant
  install -t /usr/local/bin/ downloads/controller/kube-apiserver

  install -m 600 -D -t /var/lib/kubernetes/ \
    certs/ca.key \
    certs/kube-api-server.key \
    certs/service-accounts.key
  install -m 640 -D -t /var/lib/kubernetes/ \
    certs/ca.crt \
    certs/kube-api-server.crt \
    certs/service-accounts.crt \
    encryption-config.yaml

  install -t /etc/systemd/system/ kubernetes-the-hard-way/units/kube-apiserver.service
  sed -i 's/server.kubernetes.local/server-0.kubernetes.local/' /etc/systemd/system/kube-apiserver.service
  systemctl daemon-reload
  systemctl enable kube-apiserver
  systemctl start kube-apiserver
  systemctl status --no-pager kube-apiserver


# configure kube-controller-manager (run at control plane)
[group('controlplane')]
kube-controller-manager:
  #!/usr/bin/env -S bash -x
  cd /vagrant
  install -t /usr/local/bin/ downloads/controller/kube-controller-manager

  install -m 600 -D kubeconfigs/kube-controller-manager /var/lib/kubernetes/kube-controller-manager.kubeconfig

  install -t /etc/systemd/system/ kubernetes-the-hard-way/units/kube-controller-manager.service
  systemctl daemon-reload
  systemctl enable kube-controller-manager
  systemctl start kube-controller-manager
  systemctl status --no-pager kube-controller-manager


# configure kube-scheduler (run at control plane)
[group('controlplane')]
kube-scheduler:
  #!/usr/bin/env -S bash -x
  cd /vagrant
  install -t /usr/local/bin/ downloads/controller/kube-scheduler

  install -m 600 -D kubeconfigs/kube-scheduler /var/lib/kubernetes/kube-scheduler.kubeconfig
  install -m 600 -D -t /var/lib/kubernetes/ kubernetes-the-hard-way/configs/kube-scheduler.yaml

  install -t /etc/systemd/system/ kubernetes-the-hard-way/units/kube-scheduler.service
  # Fix the path
  sed -i 's|/etc/kubernetes/config/|/var/lib/kubernetes/|' /etc/systemd/system/kube-scheduler.service
  systemctl daemon-reload
  systemctl enable kube-scheduler
  systemctl start kube-scheduler
  systemctl status --no-pager kube-scheduler


# configure rbac for the kubelet (run at control plane)
[group('controlplane')]
rbac-kubelet:
  cfg=/vagrant/kubernetes-the-hard-way/configs/kube-apiserver-to-kubelet.yaml ; \
  kubectl apply -f $cfg --kubeconfig kubeconfigs/admin


# configure cni
[group('worker')]
cni:
  mkdir -p /opt/cni/bin/
  cd /vagrant/downloads/ && \
    install -t /opt/cni/bin/ cni-plugins/*

  cd /vagrant/kubernetes-the-hard-way/configs/ && \
    install -D -m 644 -t /etc/cni/net.d/ 10-bridge.conf 99-loopback.conf 

  modprobe br-netfilter
  echo "br-netfilter" >> /etc/modules-load.d/modules.conf
  echo "net.bridge.bridge-nf-call-iptables = 1" >> /etc/sysctl.d/kubernetes.conf
  echo "net.bridge.bridge-nf-call-ip6tables = 1" >> /etc/sysctl.d/kubernetes.conf
  sysctl -p /etc/sysctl.d/kubernetes.conf

  # 10-bridge.conf is a template. Replace the CIDR with the one for this node.
  POD_CIDR=$(awk "/$(hostname -i)/ {print \$4}" machines.txt) ; \
    sed -i "s|SUBNET|${POD_CIDR}|" /etc/cni/net.d/10-bridge.conf
  
  # Restart services, if running.
  systemctl status kubelet > /dev/null 2>&1 && \
    systemctl restart kubelet || true
  systemctl status containerd > /dev/null 2>&1 && \
    systemctl restart containerd || true


# Add routes to all the pod CIDRs.
[group('worker'), group('controlplane')]
pod-routes:
  #!/usr/bin/env -S bash -x
  set -euo pipefail
  
  # Add the kubernetes hosts to /etc/hosts.
  grep -v `hostname` machines.txt | awk '{print $1, $2, $3}' >> /etc/hosts

  # Create the script to add routes to the pod CIDRs.
  SCRIPT=/etc/network/if-up.d/pod-routes

  echo '#!/bin/bash'>> ${SCRIPT}
  echo ''>> ${SCRIPT}
  echo '[ $IFACE = "eth1" ] || exit 0'>> ${SCRIPT}
  echo ''>> ${SCRIPT}

  OTHER_NODES=$(awk '{print $2}' machines.txt | grep -v server | grep -v $(hostname -s))
  for node in $OTHER_NODES; do
    ip=$(grep $node machines.txt | awk '{print $1}')
    cidr=$(awk "/$node/ {print \$4}" machines.txt)
    echo "ip route add $cidr via $ip" >> ${SCRIPT}
  done
  
  chmod +x ${SCRIPT}
  systemctl restart networking


# configure containerd
[group('worker')]
containerd:
  cd /vagrant/downloads/worker && \
    install -t /usr/local/bin/ crictl ctr runc && \
    install -t /bin/ containerd containerd-shim-runc-v2 containerd-stress

  mkdir -p /etc/containerd/
  cd /vagrant/kubernetes-the-hard-way/configs && \
    install -m 644 containerd-config.toml /etc/containerd/config.toml

  cd /vagrant/kubernetes-the-hard-way/units && \
    install -m 644 containerd.service /etc/systemd/system/
  systemctl daemon-reload
  systemctl enable containerd
  systemctl start  containerd


# configure kubelet
[group('worker')]
kubelet:
  mkdir -p /var/lib/kubelet/
  cd /vagrant && \
    install -m 600 certs/`hostname`.key /var/lib/kubelet/kubelet.key && \
    install -m 644 certs/`hostname`.crt /var/lib/kubelet/kubelet.crt && \
    install -m 644 certs/ca.crt /var/lib/kubelet/

  cd /vagrant/downloads/worker && \
    install -t /usr/local/bin/ kubelet

  cd /vagrant/kubernetes-the-hard-way/configs && \
    install -m 644 kubelet-config.yaml /var/lib/kubelet/

  cd /vagrant/kubeconfigs && \
    install -m 644 `hostname` /var/lib/kubelet/kubeconfig

  cd /vagrant/kubernetes-the-hard-way/units && \
    install -m 644 kubelet.service /etc/systemd/system/

  systemctl daemon-reload
  systemctl enable kubelet
  systemctl start  kubelet


# configure kube-proxy
[group('worker')]
kube-proxy:
  cd /vagrant/downloads/worker && \
    install -t /usr/local/bin/ kube-proxy

  cd /vagrant/kubernetes-the-hard-way/configs && \
    install -m 644 -D -t /var/lib/kube-proxy/ kube-proxy-config.yaml
  cd /vagrant/kubeconfigs && \
    install -m 644 kube-proxy /var/lib/kube-proxy/kubeconfig
  
  cd /vagrant/kubernetes-the-hard-way/units && \
    install -m 644 kube-proxy.service /etc/systemd/system/

  systemctl daemon-reload
  systemctl enable kube-proxy
  systemctl start kube-proxy