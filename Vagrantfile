# -*- mode: ruby -*-
# vi: set ft=ruby :

Vagrant.configure('2') do |config|
  # Common settings for all VMs
  config.vm.box = 'debian/bookworm64' # Debian 12

  # Prevent clock drift after suspend/resume.
  config.trigger.after [:resume, :up, :reload] do |trigger|
    trigger.info = 'Sync time'
    trigger.run_remote = { inline: "bash -c 'ntpdate pool.ntp.org '" }
  end

  config.vm.define 'server' do |node|
    node.vm.hostname = 'server.kubernetes.local'
    # Get the IP address from machines.txt.
    node.vm.network 'private_network', ip: `awk '/#{node.vm.hostname}$/ {print $1}' machines.txt`.strip, hostname: true
    # Expose kube-apiserver.
    node.vm.network 'forwarded_port', guest: 6443, host: 6443 # Expose kube-apiserver.

    node.vm.provider 'virtualbox' do |vb|
      vb.memory = 2048
      vb.cpus = 1
      vb.name = node.vm.hostname
    end
  end

  config.vm.define 'node-0' do |node|
    node.vm.hostname = 'node-0.kubernetes.local'
    # Get the IP address from machines.txt.
    node.vm.network 'private_network', ip: `awk '/#{node.vm.hostname}$/ {print $1}' machines.txt`.strip, hostname: true

    node.vm.provider 'virtualbox' do |vb|
      vb.memory = 2048
      vb.cpus = 1
      vb.name = node.vm.hostname
    end
  end

  config.vm.define 'node-1' do |node|
    node.vm.hostname = 'node-1.kubernetes.local'
    # Get the IP address from machines.txt.
    node.vm.network 'private_network', ip: `awk '/#{node.vm.hostname}$/ {print $1}' machines.txt`.strip, hostname: true

    node.vm.provider 'virtualbox' do |vb|
      vb.memory = 2048
      vb.cpus = 1
      vb.name = node.vm.hostname
    end
  end

  # Common provisioning for all machines
  config.vm.provision 'shell', name: 'provision-base', inline: <<-SHELL
    DEBIAN_FRONTEND=noninteractive apt-get update
    DEBIAN_FRONTEND=noninteractive apt-get install -y \
      curl openssh-server vim ntpdate

    # Not needed on the control plane, but installing this everywhere
    # simplifies vm provisioning.
    DEBIAN_FRONTEND=noninteractive apt-get -y install socat conntrack ipset kmod

    install /vagrant/vendor/amd64/just-1.40.0 /usr/local/bin/just

    # Add the kubernetes hosts to /etc/hosts
    egrep -q '# kubernetes hosts' /etc/hosts || \
      ( cd /vagrant && grep -v `hostname` machines.txt >> /etc/hosts )

    swapoff -a

    # Add kubectl and etcdctl to PATH. Just for usability.
    echo 'export PATH=/vagrant/downloads/client/:$PATH' >> .bashrc
  SHELL
end
