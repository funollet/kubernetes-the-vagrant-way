# -*- mode: ruby -*-
# vi: set ft=ruby :

Vagrant.configure('2') do |config|
  # Common settings for all VMs
  config.vm.box = 'debian/bookworm64' # Debian 12

  # Prevent clock drift after suspend/resume.
  config.trigger.after :resume do |trigger|
    trigger.info = 'Sync time'
    trigger.run_remote = { inline: "bash -c 'ntpdate pool.ntp.org '" }
  end

  config.vm.define 'server' do |node|
    node.vm.hostname = 'server'
    # Get the IP address from machines.txt.
    node.vm.network 'private_network', ip: `awk '/#{node.vm.hostname}$/ {print $1}' machines.txt`.strip
    # Expose kube-apiserver.
    node.vm.network 'forwarded_port', guest: 6443, host: 6443 # Expose kube-apiserver.

    node.vm.provider 'virtualbox' do |vb|
      vb.memory = 2048
      vb.cpus = 1
      vb.name = node.vm.hostname
    end

    node.vm.provision 'shell', name: "provision-control #{node.vm.hostname}", inline: <<-SHELL
      hostsed drop 127.0.1.1 > /dev/null
      # Set the hostname in /etc/hosts
      hostsed add 127.0.1.1 #{node.vm.hostname}.kubernetes.local #{node.vm.hostname} > /dev/null
      # Add the kubernetes hosts to /etc/hosts
      egrep -q '# kubernetes hosts' /etc/hosts || ( cd /vagrant && cat machines.txt >> /etc/hosts )

      # Add installed binaries to PATH
      echo 'export PATH=/vagrant/downloads/client/:$PATH' >> .bashrc
    SHELL
  end

  config.vm.define 'node-0' do |node|
    node.vm.hostname = 'node-0'
    # Get the IP address from machines.txt.
    node.vm.network 'private_network', ip: `awk '/#{node.vm.hostname}$/ {print $1}' machines.txt`.strip

    node.vm.provider 'virtualbox' do |vb|
      vb.memory = 2048
      vb.cpus = 1
      vb.name = node.vm.hostname
    end

    node.vm.provision 'shell', name: "provision-node #{node.vm.hostname}", inline: <<-SHELL
      hostsed drop 127.0.1.1 > /dev/null
      # Set the hostname in /etc/hosts
      hostsed add 127.0.1.1 #{node.vm.hostname}.kubernetes.local #{node.vm.hostname} > /dev/null
      # Add the kubernetes hosts to /etc/hosts
      egrep -q '# kubernetes hosts' /etc/hosts || ( cd /vagrant && cat machines.txt >> /etc/hosts )

      DEBIAN_FRONTEND=noninteractive apt-get -y install socat conntrack ipset kmod
      swapoff -a
    SHELL
  end

  config.vm.define 'node-1' do |node|
    node.vm.hostname = 'node-1'
    # Get the IP address from machines.txt.
    node.vm.network 'private_network', ip: `awk '/#{node.vm.hostname}$/ {print $1}' machines.txt`.strip

    node.vm.provider 'virtualbox' do |vb|
      vb.memory = 2048
      vb.cpus = 1
      vb.name = node.vm.hostname
    end

    node.vm.provision 'shell', name: "provision-node #{node.vm.hostname}", inline: <<-SHELL
      hostsed drop 127.0.1.1 > /dev/null
      # Set the hostname in /etc/hosts
      hostsed add 127.0.1.1 #{node.vm.hostname}.kubernetes.local #{node.vm.hostname} > /dev/null
      # Add the kubernetes hosts to /etc/hosts
      egrep -q '# kubernetes hosts' /etc/hosts || ( cd /vagrant && cat machines.txt >> /etc/hosts )

      DEBIAN_FRONTEND=noninteractive apt-get -y install socat conntrack ipset kmod
      swapoff -a
    SHELL
  end

  # Common provisioning for all machines
  config.vm.provision 'shell', name: 'provision-base', inline: <<-SHELL
    DEBIAN_FRONTEND=noninteractive apt-get update
    DEBIAN_FRONTEND=noninteractive apt-get install -y \
      curl openssh-server hostsed vim ntpdate

    install /vagrant/vendor/amd64/just-1.40.0 /usr/local/bin/just
  SHELL
end
