# justfile

export ARCH := "amd64"

# show this message
help:
  @just --list --unsorted

# download everything needed
download:
  #!/usr/bin/env sh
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

# cleanup downloaded files
cleanup:
  rm -rf downloads/
  rm -rf kubernetes-the-hard-way/


# provision resources common to all hosts
provision-common:
  # Configure hosts file
  hostsed add 192.168.56.20 server.kubernetes.local server > /dev/null
  hostsed add 192.168.56.30 node-0.kubernetes.local node-0 > /dev/null
  hostsed add 192.168.56.31 node-1.kubernetes.local node-1 > /dev/null

# provision a control host
provision-control host:
  hostsed drop 127.0.1.1 > /dev/null
  hostsed add 127.0.1.1 {{host}}.kubernetes.local {{host}} > /dev/null

# provision a worker node
provision-node host:
  hostsed drop 127.0.1.1 > /dev/null
  hostsed add 127.0.1.1 {{host}}.kubernetes.local {{host}} > /dev/null
