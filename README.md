# Kubernetes The Hard Way

## Disclaimer

This project is a personal, educational adaptation of [kelseyhightower/kubernetes-the-hard-way](https://github.com/kelseyhightower/kubernetes-the-hard-way) and is not intended for production use.

Steps are scripted to enable iterating and trying changes without manually repeating all the steps.

## Main differences from the original

- All steps are automated using [casey/just](https://github.com/casey/just).
- Environment setup uses [Vagrant](https://developer.hashicorp.com/vagrant) and [VirtualBox](https://www.virtualbox.org/). Other virtualization providers may work but aren't tested.
- Vagrant shared folders to distribute binaries and config files.
- Control plane node renamed to `server-0`, allows adding more nodes.
- Local dependencies are managed with [mise](https://mise.jdx.dev/).
- When possible, steps are performed locally instead of on the control plane (i.e. download binaries,
generate certificates).
- Parallel downloads thanks to `just`.
- Simplified binary downloads thanks to `ubi`.
- Use `vagrant ssh` to connect to nodes.
- Cluster accessible from the local workstation (kube-apiserver is port-forwarded).

## Steps

### Initialize local environment

If you have `mise` installed it will take care automatically of the dependencies. Otherwise,
you have a list of requirements in `mise.toml`.

```bash
just init
```

Run `just` without arguments to see the commands available.

### Install controlplane

```bash
vagrant ssh server-0
sudo su -c 'cd /vagrant ; just controlplane'
```

### Install worker nodes

```bash
vagrant ssh node-0
sudo su -c 'cd /vagrant ; just worker'
```

Repeat for every node.

### Create a DNS alias for the kube-apiserver

From your workstation,

```bash
sudo su
echo "127.0.0.1       server-0.kubernetes.local" >> /etc/hosts
```

### Connect to the cluster

From your workstation,

```bash
kubectl get nodes
```
