# justfile

export ARCH := "amd64"
export certs_dir := "certs"

# show this message
help:
  @just --list --unsorted

init:
  @just download
  @just ca
  @just certificates
  @just kubeconfigs
  @just encrypt-config

control-nodes:
  @just etcd
  @just kube-apiserver
  @just kube-controller-manager
  @just kube-scheduler
  @just rbac-kubelet

worker-nodes:
  @just cni
  @just containerd
  @just kubelet
  @just kube-proxy


# download everything needed
download:
  #!/usr/bin/env -S bash -x
  git clone --depth 1 \
    https://github.com/kelseyhightower/kubernetes-the-hard-way.git

  wget -q --show-progress \
    --https-only \
    --timestamping \
    -P downloads \
    -i kubernetes-the-hard-way/downloads-${ARCH}.txt

  # sort it
  mkdir -p downloads/{client,cni-plugins,controller,worker}
  tar -xvf downloads/crictl-v1.32.0-linux-${ARCH}.tar.gz \
    -C downloads/worker/
  tar -xvf downloads/containerd-2.1.0-beta.0-linux-${ARCH}.tar.gz \
    --strip-components 1 \
    -C downloads/worker/
  tar -xvf downloads/cni-plugins-linux-${ARCH}-v1.6.2.tgz \
    -C downloads/cni-plugins/
  tar -xvf downloads/etcd-v3.6.0-rc.3-linux-${ARCH}.tar.gz \
    -C downloads/ \
    --strip-components 1 \
    etcd-v3.6.0-rc.3-linux-${ARCH}/etcdctl \
    etcd-v3.6.0-rc.3-linux-${ARCH}/etcd
  mv downloads/{etcdctl,kubectl} downloads/client/
  mv downloads/{etcd,kube-apiserver,kube-controller-manager,kube-scheduler} \
    downloads/controller/
  mv downloads/{kubelet,kube-proxy} downloads/worker/
  mv downloads/runc.${ARCH} downloads/worker/runc

  rm -rf downloads/*gz
  chmod +x downloads/{client,cni-plugins,controller,worker}/*

  mkdir -p ${certs_dir}

# cleanup files created or downloaded
cleanup:
  -rm -rf downloads/
  -rm -rf kubernetes-the-hard-way/
  -rm -r certs/
  -rm encryption-config.yaml


# generate CA certificates
ca:
  cd ${certs_dir} && \
  test -f ca.key || \
  openssl genrsa -out ca.key 4096

  cd ${certs_dir} && \
  test -f ca.crt || \
  openssl req -x509 -new -sha512 -noenc \
    -key ca.key -days 3653 \
    -config ../kubernetes-the-hard-way/ca.conf \
    -out ca.crt


[private]
generate-cert name:
  cd ${certs_dir} && \
  ( test -f "{{name}}.key" || \
  openssl genrsa -out "{{name}}.key" 4096 )

  cd ${certs_dir} && \
  ( test -f "{{name}}.csr" || \
  openssl req -new -key "{{name}}.key" -sha256 \
    -config "../kubernetes-the-hard-way/ca.conf" -section {{name}} \
    -out "{{name}}.csr" )

  cd ${certs_dir} && \
  ( test -f "{{name}}.crt" || \
  openssl x509 -req -days 3653 -in "{{name}}.csr" \
    -copy_extensions copyall \
    -sha256 -CA "ca.crt" \
    -CAkey "ca.key" \
    -CAcreateserial \
    -out "{{name}}.crt" )


# generate kubernetes certificates
certificates:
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
    --server=https://{{master}}.kubernetes.local:6443 \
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
kubeconfigs: \
      (generate-kubeconfig "node-0" "server" "system:node:node-0") \
      (generate-kubeconfig "node-1" "server" "system:node:node-1") \
      (generate-kubeconfig "kube-proxy" "server" "system:kube-proxy") \
      (generate-kubeconfig "kube-controller-manager" "server" "system:kube-controller-manager") \
      (generate-kubeconfig "kube-scheduler" "server" "system:kube-scheduler") \
      (generate-kubeconfig "admin" "server" "system:admin")


# generate config for data encryption at rest
encrypt-config:
  #!/usr/bin/env -S bash -x
  export ENCRYPTION_KEY=$(head -c 32 /dev/urandom | base64)
  envsubst < kubernetes-the-hard-way/configs/encryption-config.yaml > encryption-config.yaml


# configure a single-node etcd cluster (run  at control plane)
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

  systemctl status etcd
  etcdctl member list


# configure kube-apiserver (run  at control plane)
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
  systemctl daemon-reload
  systemctl enable kube-apiserver
  systemctl start kube-apiserver
  systemctl status kube-apiserver


# configure kube-controller-manager (run  at control plane)
kube-controller-manager:
  #!/usr/bin/env -S bash -x
  cd /vagrant
  install -t /usr/local/bin/ downloads/controller/kube-controller-manager

  install -m 600 -D kubeconfigs/kube-controller-manager /var/lib/kubernetes/kube-controller-manager.kubeconfig

  install -t /etc/systemd/system/ kubernetes-the-hard-way/units/kube-controller-manager.service
  systemctl daemon-reload
  systemctl enable kube-controller-manager
  systemctl start kube-controller-manager
  systemctl status kube-controller-manager


# configure kube-scheduler (run  at control plane)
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
  systemctl status kube-scheduler


# configure rbac for the kubelet (run  at control plane)
rbac-kubelet:
  cd /vagrant/ ; \
  ./downloads/client/kubectl apply -f kubernetes-the-hard-way/configs/kube-apiserver-to-kubelet.yaml \
    --kubeconfig kubeconfigs/admin


# configure cni
cni:
  cd /vagrant/downloads/ && \
    install -t /usr/local/bin/ cni-plugins/*

  cd /vagrant/kubernetes-the-hard-way/configs/ && \
    install -D -m 644 -t /etc/cni/net.d/ 10-bridge.conf 99-loopback.conf 

  modprobe br-netfilter
  echo "br-netfilter" >> /etc/modules-load.d/modules.conf
  echo "net.bridge.bridge-nf-call-iptables = 1" >> /etc/sysctl.d/kubernetes.conf
  echo "net.bridge.bridge-nf-call-ip6tables = 1" >> /etc/sysctl.d/kubernetes.conf
  sysctl -p /etc/sysctl.d/kubernetes.conf


# configure containerd
containerd:
  cd /vagrant/downloads/worker && \
    install -t /usr/local/bin/ crictl ctr runc
  cd /vagrant/downloads/worker && \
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
kubelet:
  mkdir -p /var/lib/kubelet/
  cd /vagrant && install -m 600 \
    certs/`hostname`.key /var/lib/kubelet/kubelet.key
  cd /vagrant && install -m 644 \
    certs/`hostname`.crt /var/lib/kubelet/kubelet.crt
  cd /vagrant && install -m 644 certs/ca.crt /var/lib/kubelet/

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


# configure kubectl to access the cluster
config-kubectl:
  kubectl config set-cluster kubernetes-the-hard-way \
    --certificate-authority=certs/ca.crt \
    --embed-certs=true \
    --server=https://server.kubernetes.local:6443

  kubectl config set-credentials admin \
    --client-certificate=certs/admin.crt \
    --client-key=certs/admin.key

  kubectl config set-context kubernetes-the-hard-way \
    --cluster=kubernetes-the-hard-way \
    --user=admin

  kubectl config use-context kubernetes-the-hard-way
