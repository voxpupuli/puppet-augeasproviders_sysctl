# frozen_string_literal: true

require 'spec_helper'

provider_class = Puppet::Type.type(:sysctl).provider(:augeas)

describe provider_class do
  before do
    allow(FileTest).to receive(:exist?).and_return(false)
    allow(FileTest).to receive(:exist?).with('/etc/sysctl.conf').and_return(true)

    # TODO: Is there a better way?
    # provider_class.instance_variable_set(:@resource_cache, nil)

    # This needs to be a list of all sysctls used in the tests so that prefetch
    # works and the provider doesn't fail on an invalid key.
    allow(provider_class).to receive(:sysctl).with(['-a']).and_return([
      'net.ipv4.ip_forward = 1',
      'net.bridge.bridge-nf-call-iptables = 0',
      'kernel.sem = 100   13000 11  1200',
      'kernel.sysrq = 0',
      'net.ipv4.conf.default.rp_filter = 1',
      '',
    ].join("\n"))
  end

  before(:all) { @tmpdir = Dir.mktmpdir }
  after(:all) { FileUtils.remove_entry_secure @tmpdir }

  context 'with no existing file' do
    let(:target) { File.join(@tmpdir, 'new_file') }

    before do
      expect(provider_class).to receive(:sysctl).with(['-e', 'net.ipv4.ip_forward']).and_return('net.ipv4.ip_forward=0')
      expect(provider_class).to receive(:sysctl).with('-w', 'net.ipv4.ip_forward=1')
      expect(provider_class).to receive(:sysctl).with('-n', 'net.ipv4.ip_forward').at_least(:once).and_return('1')
      expect(provider_class).to receive(:sysctl).with(['-e', 'net.ipv4.ip_forward']).and_return('net.ipv4.ip_forward=1')
    end

    it 'creates simple new entry' do
      apply!(Puppet::Type.type(:sysctl).new(
               name: 'net.ipv4.ip_forward',
               value: '1',
               target: target,
               provider: 'augeas',
             ))

      augparse(target, 'Sysctl.lns', '
        { "net.ipv4.ip_forward" = "1" }
      ')
    end
  end

  context 'with empty file' do
    let(:tmptarget) { aug_fixture('empty') }
    let(:target) { tmptarget.path }

    before do
      expect(provider_class).to receive(:sysctl).with(['-e', 'net.ipv4.ip_forward']).and_return('net.ipv4.ip_forward=0')
      expect(provider_class).to receive(:sysctl).with('-w', 'net.ipv4.ip_forward=1')
      expect(provider_class).to receive(:sysctl).with('-n', 'net.ipv4.ip_forward').at_least(:once).and_return('1')
      expect(provider_class).to receive(:sysctl).with(['-e', 'net.ipv4.ip_forward']).and_return('net.ipv4.ip_forward=1')
    end

    it 'creates simple new entry' do
      apply!(Puppet::Type.type(:sysctl).new(
               name: 'net.ipv4.ip_forward',
               value: '1',
               target: target,
               provider: 'augeas',
             ))

      augparse(target, 'Sysctl.lns', '
        { "net.ipv4.ip_forward" = "1" }
      ')
    end

    it 'creates an entry using the val parameter instead of value' do
      apply!(Puppet::Type.type(:sysctl).new(
               name: 'net.ipv4.ip_forward',
               val: '1',
               target: target,
               provider: 'augeas',
             ))

      augparse(target, 'Sysctl.lns', '
        { "net.ipv4.ip_forward" = "1" }
      ')
    end

    it 'creates new entry with comment' do
      apply!(Puppet::Type.type(:sysctl).new(
               name: 'net.ipv4.ip_forward',
               value: '1',
               comment: 'test',
               target: target,
               provider: 'augeas',
             ))

      augparse(target, 'Sysctl.lns', '
        { "#comment" = "net.ipv4.ip_forward: test" }
        { "net.ipv4.ip_forward" = "1" }
      ')
    end

    it 'creates new entry with UTF-8 comment idempotently' do
      apply!(Puppet::Type.type(:sysctl).new(
               name: 'net.ipv4.ip_forward',
               value: '1',
               comment: 'Für Podman DNS',
               target: target,
               provider: 'augeas',
             ))

      aug_open(target, 'Sysctl.lns') do |aug|
        expect(aug.get('#comment').force_encoding(Encoding::UTF_8)).to eq('net.ipv4.ip_forward: Für Podman DNS')
      end
    end
  end

  context 'when persisting a key missing from the live system' do
    let(:tmptarget) { aug_fixture('empty') }
    let(:target) { tmptarget.path }

    before do
      expect(provider_class).to receive(:sysctl).with(['-e', 'net.future.key']).twice.and_return('')
      expect(provider_class).not_to receive(:sysctl).with('-n', 'net.future.key')
      expect(provider_class).not_to receive(:sysctl).with('-w', 'net.future.key=1')
    end

    it 'creates the entry without applying it' do
      apply!(Puppet::Type.type(:sysctl).new(
               name: 'net.future.key',
               ensure: 'present',
               value: '1',
               comment: 'test',
               apply: false,
               target: target,
               provider: 'augeas',
             ))

      augparse(target, 'Sysctl.lns', '
        { "#comment" = "net.future.key: test" }
        { "net.future.key" = "1" }
      ')
    end

    it 'creates the entry without ensure' do
      apply!(Puppet::Type.type(:sysctl).new(
               name: 'net.future.key',
               value: '1',
               apply: false,
               target: target,
               provider: 'augeas',
             ))

      augparse(target, 'Sysctl.lns', '
        { "net.future.key" = "1" }
      ')
    end
  end

  context 'when the key is missing at prefetch' do
    let(:tmptarget) { aug_fixture('empty') }
    let(:target) { tmptarget.path }

    it 'accepts a key that appeared on the live system' do
      expect(provider_class).to receive(:sysctl).with(['-e', 'net.bridge.bridge-nf-call-iptables']).twice.and_return('', 'net.bridge.bridge-nf-call-iptables = 1')
      expect(provider_class).to receive(:sysctl).with('-n', 'net.bridge.bridge-nf-call-iptables').at_least(:once).and_return('0', '0', '1')
      expect(provider_class).to receive(:sysctl).with('-w', 'net.bridge.bridge-nf-call-iptables=1')

      apply!(Puppet::Type.type(:sysctl).new(
               name: 'net.bridge.bridge-nf-call-iptables',
               value: '1',
               target: target,
               provider: 'augeas',
             ))

      augparse(target, 'Sysctl.lns', '
        { "net.bridge.bridge-nf-call-iptables" = "1" }
      ')
    end

    it 'rejects a key missing from the live system' do
      expect(provider_class).to receive(:sysctl).with(['-e', 'net.bogus']).and_return('')
      expect(provider_class).to receive(:sysctl).with('-n', 'net.bogus').once.and_raise(Puppet::ExecutionFailure, 'unknown key')
      expect(provider_class).not_to receive(:sysctl).with('-w', 'net.bogus=1')

      txn = apply(Puppet::Type.type(:sysctl).new(
                    name: 'net.bogus',
                    value: '1',
                    target: target,
                    provider: 'augeas',
                  ))

      expect(txn.any_failed?).not_to be_nil
      expect(@logs.map(&:message)).to include('Could not evaluate: Error: `net.bogus` is not a valid sysctl key')
    end
  end

  context 'when prefetching many resources' do
    let(:tmptarget) { aug_fixture('empty') }
    let(:target) { tmptarget.path }
    let(:names) { (1..31).map { |i| "net.test.key#{i}" } }
    let(:resources) do
      names.to_h do |name|
        [name, Puppet::Type.type(:sysctl).new(name: name, value: '1', target: target, provider: 'augeas')]
      end
    end

    it 'queries each chunk of keys once' do
      expect(provider_class).to receive(:sysctl).with(['-e'] + names[0, 30]).once.and_return("net.test.key1 = 1\n")
      expect(provider_class).to receive(:sysctl).with(['-e', names[30]]).once.and_return("net.test.key31 = 1\n")

      expect(provider_class.instances(resources).map(&:name)).to eq(['net.test.key1', 'net.test.key31'])
    end
  end

  context 'with full file' do
    let(:tmptarget) { aug_fixture('full') }
    let(:target) { tmptarget.path }

    it 'lists instances' do
      allow(provider_class).to receive(:target).and_return(target)

      inst = provider_class.instances.map do |p|
        {
          name: p.get(:name),
          ensure: p.get(:ensure),
          value: p.get(:value),
          comment: p.get(:comment),
        }
      end

      expect(inst.size).to eq(9)
      expect(inst[0]).to eq({ name: 'net.ipv4.ip_forward', ensure: :present, value: '0', comment: :absent })
      expect(inst[1]).to eq({ name: 'net.ipv4.conf.default.rp_filter', ensure: :present, value: '1', comment: :absent })
      expect(inst[2]).to eq({ name: 'net.ipv4.conf.default.accept_source_route', ensure: :present, value: '0', comment: 'Do not accept source routing' })
      expect(inst[3]).to eq({ name: 'kernel.sysrq', ensure: :present, value: '0', comment: 'controls the System Request debugging functionality of the kernel' })
    end

    it 'creates new entry next to commented out entry' do
      expect(provider_class).to receive(:sysctl).with(['-e', 'net.bridge.bridge-nf-call-iptables']).and_return('net.bridge.bridge-nf-call-iptables=0')
      expect(provider_class).to receive(:sysctl).with('-w', 'net.bridge.bridge-nf-call-iptables=1')
      expect(provider_class).to receive(:sysctl).with('-n', 'net.bridge.bridge-nf-call-iptables').at_least(:once).and_return('1')
      expect(provider_class).to receive(:sysctl).with(['-e', 'net.bridge.bridge-nf-call-iptables']).and_return('net.bridge.bridge-nf-call-iptables=1')

      apply!(Puppet::Type.type(:sysctl).new(
               name: 'net.bridge.bridge-nf-call-iptables',
               value: '1',
               target: target,
               provider: 'augeas',
             ))

      augparse_filter(target, 'Sysctl.lns', '*[preceding-sibling::#comment[.="Disable netfilter on bridges."]]', '
        { "net.bridge.bridge-nf-call-ip6tables" = "0" }
        { "#comment" = "net.bridge.bridge-nf-call-iptables = 0" }
        { "net.bridge.bridge-nf-call-iptables" = "1" }
        { "net.bridge.bridge-nf-call-arptables" = "0" }
      ')
    end

    it 'equates multi-part values with tabs in' do
      expect(provider_class).to receive(:sysctl).with(['-e', 'kernel.sem']).and_return("kernel.sem=123\t123\t123\t123")
      expect(provider_class).to receive(:sysctl).with('-n', 'kernel.sem').at_least(:once).and_return("150\t12000\t12\t1000")
      expect(provider_class).to receive(:sysctl).with('-w', 'kernel.sem=150   12000 12  1000')
      expect(provider_class).to receive(:sysctl).with(['-e', 'kernel.sem']).and_return("kernel.sem=150\t12000\t12\t1000")

      apply!(Puppet::Type.type(:sysctl).new(
               name: 'kernel.sem',
               value: '150   12000 12  1000',
               apply: true,
               target: target,
               provider: 'augeas',
             ))

      augparse_filter(target, 'Sysctl.lns', 'kernel.sem', '
        { "kernel.sem" = "150   12000 12  1000" }
      ')
    end

    it 'deletes entries' do
      mock_sysctl_noop('kernel.sysrq', '0')

      apply!(Puppet::Type.type(:sysctl).new(
               name: 'kernel.sysrq',
               ensure: 'absent',
               target: target,
               provider: 'augeas',
             ))

      aug_open(target, 'Sysctl.lns') do |aug|
        expect(aug.match('kernel.sysrq')).to eq([])
        expect(aug.match("#comment[. =~ regexp('kernel.sysrq:.*')]")).to eq([])
      end
    end

    context 'when system and config values are set to different values' do
      it 'updates value with augeas and sysctl' do
        expect(provider_class).to receive(:sysctl).with(['-e', 'net.ipv4.ip_forward']).and_return('net.ipv4.ip_forward=3')
        expect(provider_class).to receive(:sysctl).with('-n', 'net.ipv4.ip_forward').at_least(:once).and_return('3', '1')
        expect(provider_class).to receive(:sysctl).with('-w', 'net.ipv4.ip_forward=1')
        expect(provider_class).to receive(:sysctl).with(['-e', 'net.ipv4.ip_forward']).and_return('net.ipv4.ip_forward=1')

        apply!(Puppet::Type.type(:sysctl).new(
                 name: 'net.ipv4.ip_forward',
                 value: '1',
                 apply: true,
                 target: target,
                 provider: 'augeas',
               ))

        augparse_filter(target, 'Sysctl.lns', 'net.ipv4.ip_forward', '
          { "net.ipv4.ip_forward" = "1" }
        ')

        expect(@logs.first).not_to be_nil
        expect(@logs.first.message).to eq("changed configuration value from '0' to '1' and live value from '3' to '1'")
      end

      it 'updates value with augeas only' do
        expect(provider_class).to receive(:sysctl).with(['-e', 'net.ipv4.ip_forward']).and_return('')
        expect(provider_class).not_to receive(:sysctl).with('-n', 'net.ipv4.ip_forward')
        expect(provider_class).not_to receive(:sysctl).with('-w', 'net.ipv4.ip_forward=1')
        expect(provider_class).to receive(:sysctl).with(['-e', 'net.ipv4.ip_forward']).and_return('')

        apply!(Puppet::Type.type(:sysctl).new(
                 name: 'net.ipv4.ip_forward',
                 value: '1',
                 apply: false,
                 target: target,
                 provider: 'augeas',
               ))

        augparse_filter(target, 'Sysctl.lns', 'net.ipv4.ip_forward', '
          { "net.ipv4.ip_forward" = "1" }
        ')

        expect(@logs.first).not_to be_nil
        expect(@logs.first.message).to eq("changed configuration value from '0' to '1'")
      end
    end

    context 'when system and config values are set to the same value' do
      it 'updates value with augeas and sysctl' do
        expect(provider_class).to receive(:sysctl).with(['-e', 'net.ipv4.ip_forward']).and_return('net.ipv4.ip_forward=0')
        expect(provider_class).to receive(:sysctl).with('-n', 'net.ipv4.ip_forward').at_least(:once).and_return('0', '1')
        expect(provider_class).to receive(:sysctl).with('-w', 'net.ipv4.ip_forward=1')
        expect(provider_class).to receive(:sysctl).with(['-e', 'net.ipv4.ip_forward']).and_return('net.ipv4.ip_forward=1')

        apply!(Puppet::Type.type(:sysctl).new(
                 name: 'net.ipv4.ip_forward',
                 value: '1',
                 apply: true,
                 target: target,
                 provider: 'augeas',
               ))

        augparse_filter(target, 'Sysctl.lns', 'net.ipv4.ip_forward', '
          { "net.ipv4.ip_forward" = "1" }
        ')

        expect(@logs.first).not_to be_nil
        expect(@logs.first.message).to eq("changed configuration value from '0' to '1' and live value from '0' to '1'")
      end

      it 'updates value with augeas only' do
        expect(provider_class).to receive(:sysctl).with(['-e', 'net.ipv4.ip_forward']).and_return('')
        expect(provider_class).not_to receive(:sysctl).with('-n', 'net.ipv4.ip_forward')
        expect(provider_class).not_to receive(:sysctl).with('-w', 'net.ipv4.ip_forward=1')
        expect(provider_class).to receive(:sysctl).with(['-e', 'net.ipv4.ip_forward']).and_return('')

        apply!(Puppet::Type.type(:sysctl).new(
                 name: 'net.ipv4.ip_forward',
                 value: '1',
                 apply: false,
                 target: target,
                 provider: 'augeas',
               ))

        augparse_filter(target, 'Sysctl.lns', 'net.ipv4.ip_forward', '
          { "net.ipv4.ip_forward" = "1" }
        ')

        expect(@logs.first).not_to be_nil
        expect(@logs.first.message).to eq("changed configuration value from '0' to '1'")
      end
    end

    context 'when only system value is set to target value' do
      it 'updates value with augeas only' do
        expect(provider_class).to receive(:sysctl).with(['-e', 'net.ipv4.ip_forward']).and_return('net.ipv4.ip_forward=1')
        expect(provider_class).to receive(:sysctl).with('-n', 'net.ipv4.ip_forward').exactly(3).times.and_return('1')
        # Values not in sync, system update forced anyway
        expect(provider_class).to receive(:sysctl).with('-w', 'net.ipv4.ip_forward=1').once.and_return('1')
        expect(provider_class).to receive(:sysctl).with(['-e', 'net.ipv4.ip_forward']).and_return('net.ipv4.ip_forward=1')

        apply!(Puppet::Type.type(:sysctl).new(
                 name: 'net.ipv4.ip_forward',
                 value: '1',
                 apply: true,
                 target: target,
                 provider: 'augeas',
               ))

        augparse_filter(target, 'Sysctl.lns', 'net.ipv4.ip_forward', '
          { "net.ipv4.ip_forward" = "1" }
        ')

        expect(@logs.first).not_to be_nil
        expect(@logs.first.message).to eq("changed configuration value from '0' to '1'")
      end

      it 'updates value with augeas only and never run sysctl' do
        expect(provider_class).to receive(:sysctl).with(['-e', 'net.ipv4.ip_forward']).and_return('')
        expect(provider_class).not_to receive(:sysctl).with('-n', 'net.ipv4.ip_forward')
        expect(provider_class).not_to receive(:sysctl).with('-w', 'net.ipv4.ip_forward=1')
        expect(provider_class).to receive(:sysctl).with(['-e', 'net.ipv4.ip_forward']).and_return('')

        apply!(Puppet::Type.type(:sysctl).new(
                 name: 'net.ipv4.ip_forward',
                 value: '1',
                 apply: false,
                 target: target,
                 provider: 'augeas',
               ))

        augparse_filter(target, 'Sysctl.lns', 'net.ipv4.ip_forward', '
          { "net.ipv4.ip_forward" = "1" }
        ')

        expect(@logs.first).not_to be_nil
        expect(@logs.first.message).to eq("changed configuration value from '0' to '1'")
      end
    end

    context 'when only config value is set to target value' do
      it 'updates value with sysctl only' do
        expect(provider_class).to receive(:sysctl).with(['-e', 'net.ipv4.ip_forward']).and_return('net.ipv4.ip_forward=1')
        expect(provider_class).to receive(:sysctl).with('-n', 'net.ipv4.ip_forward').exactly(3).times.and_return('1', '0')
        # Values not in sync, system update forced anyway
        expect(provider_class).to receive(:sysctl).with('-w', 'net.ipv4.ip_forward=0').once.and_return('0')
        expect(provider_class).to receive(:sysctl).with(['-e', 'net.ipv4.ip_forward']).and_return('net.ipv4.ip_forward=0')

        apply!(Puppet::Type.type(:sysctl).new(
                 name: 'net.ipv4.ip_forward',
                 value: '0',
                 apply: true,
                 target: target,
                 provider: 'augeas',
               ))

        augparse_filter(target, 'Sysctl.lns', 'net.ipv4.ip_forward', '
          { "net.ipv4.ip_forward" = "0" }
        ')

        expect(@logs.first).not_to be_nil
        expect(@logs.first.message).to eq("changed live value from '1' to '0'")
      end

      it 'does not update value with sysctl' do
        expect(provider_class).to receive(:sysctl).with(['-e', 'net.ipv4.ip_forward']).and_return('net.ipv4.ip_forward=0')
        expect(provider_class).not_to receive(:sysctl).with('-n', 'net.ipv4.ip_forward')
        expect(provider_class).not_to receive(:sysctl).with('-w', 'net.ipv4.ip_forward=0')
        expect(provider_class).to receive(:sysctl).with(['-e', 'net.ipv4.ip_forward']).and_return('net.ipv4.ip_forward=0')

        apply!(Puppet::Type.type(:sysctl).new(
                 name: 'net.ipv4.ip_forward',
                 value: '0',
                 apply: false,
                 target: target,
                 provider: 'augeas',
               ))

        augparse_filter(target, 'Sysctl.lns', 'net.ipv4.ip_forward', '
          { "net.ipv4.ip_forward" = "0" }
        ')

        expect(@logs.first).to be_nil
      end
    end

    context 'when the kernel does not take the live value' do
      it 'fails' do
        expect(provider_class).to receive(:sysctl).with(['-e', 'net.ipv4.ip_forward']).and_return('net.ipv4.ip_forward=0')
        expect(provider_class).to receive(:sysctl).with('-n', 'net.ipv4.ip_forward').twice.and_return('0')
        expect(provider_class).to receive(:sysctl).with('-w', 'net.ipv4.ip_forward=5')

        txn = apply(Puppet::Type.type(:sysctl).new(
                      name: 'net.ipv4.ip_forward',
                      value: '5',
                      target: target,
                      provider: 'augeas',
                    ))

        expect(txn.any_failed?).not_to be_nil
        expect(@logs.map(&:message)).to include("Could not evaluate: Failed to set live value of `net.ipv4.ip_forward` to '5', got '0'")
      end

      it 'does not fail in silent mode' do
        expect(provider_class).to receive(:sysctl).with(['-e', 'net.ipv4.ip_forward']).and_return('net.ipv4.ip_forward=0')
        expect(provider_class).not_to receive(:sysctl).with('-n', 'net.ipv4.ip_forward')
        expect(provider_class).to receive(:sysctl).with('-w', 'net.ipv4.ip_forward=5')

        txn = apply(Puppet::Type.type(:sysctl).new(
                      name: 'net.ipv4.ip_forward',
                      value: '5',
                      silent: true,
                      target: target,
                      provider: 'augeas',
                    ))

        expect(txn.any_failed?).to be_nil
      end
    end

    context 'when updating comment' do
      it 'changes comment' do
        expect(provider_class).to receive(:sysctl).with(['-e', 'kernel.sysrq']).twice.and_return('kernel.sysrq=enables the SysRq feature')

        apply!(Puppet::Type.type(:sysctl).new(
                 name: 'kernel.sysrq',
                 comment: 'enables the SysRq feature',
                 target: target,
                 provider: 'augeas',
               ))

        aug_open(target, 'Sysctl.lns') do |aug|
          expect(aug.match("#comment[. = 'SysRq setting']")).not_to eq([])
          expect(aug.match("#comment[. = 'kernel.sysrq: enables the SysRq feature']")).not_to eq([])
        end
      end

      it 'removes comment' do
        expect(provider_class).to receive(:sysctl).with(['-e', 'kernel.sysrq']).twice.and_return('kernel.sysrq=enables the SysRq feature')

        apply!(Puppet::Type.type(:sysctl).new(
                 name: 'kernel.sysrq',
                 comment: '',
                 target: target,
                 provider: 'augeas',
               ))

        aug_open(target, 'Sysctl.lns') do |aug|
          expect(aug.match("#comment[. =~ regexp('kernel.sysrq:.*')]")).to eq([])
          expect(aug.match("#comment[. = 'SysRq setting']")).not_to eq([])
        end
      end
    end

    context 'when not persisting' do
      it 'does not persist the value on disk' do
        expect(provider_class).to receive(:sysctl).with(['-e', 'net.ipv4.ip_forward']).and_return('net.ipv4.ip_forward=0')
        expect(provider_class).to receive(:sysctl).with('-n', 'net.ipv4.ip_forward').exactly(3).times.and_return('0', '1')
        expect(provider_class).to receive(:sysctl).with('-w', 'net.ipv4.ip_forward=1').once
        expect(provider_class).to receive(:sysctl).with(['-e', 'net.ipv4.ip_forward']).and_return('net.ipv4.ip_forward=1')

        apply!(Puppet::Type.type(:sysctl).new(
                 name: 'net.ipv4.ip_forward',
                 value: '1',
                 apply: true,
                 target: target,
                 provider: 'augeas',
                 persist: false,
               ))

        augparse_filter(target, 'Sysctl.lns', 'net.ipv4.ip_forward', '
          { "net.ipv4.ip_forward" = "0" }
        ')

        expect(@logs.first).not_to be_nil
        expect(@logs.first.message).to eq("changed live value from '0' to '1'")
      end

      it 'does not add comment to the value on disk' do
        expect(provider_class).to receive(:sysctl).with(['-e', 'net.ipv4.ip_forward']).twice.and_return('net.ipv4.ip_forward=1')

        apply!(Puppet::Type.type(:sysctl).new(
                 name: 'net.ipv4.ip_forward',
                 target: target,
                 provider: 'augeas',
                 persist: false,
                 comment: 'This is a test',
               ))

        aug_open(target, 'Sysctl.lns') do |aug|
          expect(aug.get('net.ipv4.ip_forward')).to eq('0')
          expect(aug.get('#comment[4]')).to eq('Controls IP packet forwarding')
        end

        expect(@logs.first).to be_nil
      end
    end

    context 'when silent and the key does not exist' do
      it 'does not add a comment' do
        expect(provider_class).to receive(:sysctl).with(['-e', 'fs.missing']).twice.and_return('')
        allow(provider_class).to receive(:sysctl).with('-n', 'fs.missing').and_raise(Puppet::ExecutionFailure, 'unknown key')
        expect(provider_class).not_to receive(:sysctl).with('-w', 'fs.missing=1')

        apply!(Puppet::Type.type(:sysctl).new(
                 name: 'fs.missing',
                 value: '1',
                 comment: 'test comment',
                 silent: true,
                 target: target,
                 provider: 'augeas',
               ))

        aug_open(target, 'Sysctl.lns') do |aug|
          expect(aug.match("#comment[. =~ regexp('fs.missing:.*')]")).to eq([])
        end

        expect(@logs.first).to be_nil
      end
    end
  end

  context 'with small file' do
    let(:tmptarget) { aug_fixture('small') }
    let(:target) { tmptarget.path }

    describe 'when updating comment' do
      it 'adds comment' do
        expect(provider_class).to receive(:sysctl).with(['-e', 'net.ipv4.ip_forward']).twice.and_return('net.ipv4.ip_forward=1')

        apply!(Puppet::Type.type(:sysctl).new(
                 name: 'net.ipv4.ip_forward',
                 comment: 'test comment',
                 target: target,
                 provider: 'augeas',
               ))

        augparse(target, 'Sysctl.lns', '
          { "#comment" = "Kernel sysctl configuration file" }
          { }
          { "#comment" = "For binary values, 0 is disabled, 1 is enabled.  See sysctl(8) and" }
          { "#comment" = "sysctl.conf(5) for more details." }
          { }
          { "#comment" = "Controls IP packet forwarding" }
          { "#comment" = "net.ipv4.ip_forward: test comment" }
          { "net.ipv4.ip_forward" = "0" }
          { }
        ')
      end
    end
  end

  # Helper: set up sysctl command mocks for an update operation.
  # Mocks -e (prefetch, twice), -n (live value check), -w (set value).
  def mock_sysctl_update(key, current_value, new_value)
    expect(described_class).to receive(:sysctl).with(['-e', key]).and_return("#{key}=#{current_value}")
    expect(described_class).to receive(:sysctl).with('-n', key).at_least(:once).and_return(current_value, new_value)
    expect(described_class).to receive(:sysctl).with('-w', "#{key}=#{new_value}")
    expect(described_class).to receive(:sysctl).with(['-e', key]).and_return("#{key}=#{new_value}")
  end

  # Helper: set up sysctl mocks for a no-change prefetch (no -n/-w calls).
  def mock_sysctl_noop(key, value)
    expect(described_class).to receive(:sysctl).with(['-e', key]).twice.and_return("#{key}=#{value}")
  end

  context 'with duplicate entries' do
    let(:tmptarget) { aug_fixture('duplicates') }
    let(:target) { tmptarget.path }

    # --- positive: read path ---

    it 'lists instances without duplicate names' do
      allow(provider_class).to receive(:target).and_return(target)

      names = provider_class.instances.map { |p| p.get(:name) }
      duplicates = names.select { |n| names.count(n) > 1 }

      expect(duplicates).to eq([])
    end

    # --- positive: update with managed comments on both entries ---

    it 'updates value, preserves first managed comment, removes duplicate managed comment' do
      mock_sysctl_update('net.ipv4.ip_forward', '0', '2')

      apply!(Puppet::Type.type(:sysctl).new(
               name: 'net.ipv4.ip_forward',
               value: '2',
               target: target,
               provider: 'augeas',
             ))

      aug_open(target, 'Sysctl.lns') do |aug|
        expect(aug.match('net.ipv4.ip_forward').length).to eq(1)
        expect(aug.get('net.ipv4.ip_forward')).to eq('2')
        expect(aug.match("#comment[. = 'net.ipv4.ip_forward: first managed comment']")).not_to eq([])
        expect(aug.match("#comment[. = 'net.ipv4.ip_forward: second managed comment']")).to eq([])
      end
    end

    # --- positive: update bare duplicate (no managed comments) ---

    it 'updates bare duplicate key (managed comment on first only)' do
      mock_sysctl_update('kernel.sysrq', '0', '1')

      apply!(Puppet::Type.type(:sysctl).new(
               name: 'kernel.sysrq',
               value: '1',
               target: target,
               provider: 'augeas',
             ))

      aug_open(target, 'Sysctl.lns') do |aug|
        expect(aug.match('kernel.sysrq').length).to eq(1)
        expect(aug.get('kernel.sysrq')).to eq('1')
        expect(aug.match("#comment[. = 'kernel.sysrq: controls the System Request debugging functionality']")).not_to eq([])
      end
    end

    # --- positive: non-duplicate entry in file with duplicates ---

    it 'updates non-duplicate entry without affecting duplicated keys' do
      mock_sysctl_update('net.ipv4.conf.default.rp_filter', '1', '0')

      apply!(Puppet::Type.type(:sysctl).new(
               name: 'net.ipv4.conf.default.rp_filter',
               value: '0',
               target: target,
               provider: 'augeas',
             ))

      aug_open(target, 'Sysctl.lns') do |aug|
        expect(aug.match('net.ipv4.conf.default.rp_filter').length).to eq(1)
        expect(aug.get('net.ipv4.conf.default.rp_filter')).to eq('0')
        # Duplicate keys left alone (we only managed rp_filter)
        expect(aug.match('net.ipv4.ip_forward').length).to eq(2)
        expect(aug.match('kernel.sysrq').length).to eq(2)
      end
    end

    # --- positive: value + comment together with duplicates ---

    it 'updates both value and comment on duplicated key' do
      mock_sysctl_update('net.ipv4.ip_forward', '0', '3')

      apply!(Puppet::Type.type(:sysctl).new(
               name: 'net.ipv4.ip_forward',
               value: '3',
               comment: 'updated via puppet',
               target: target,
               provider: 'augeas',
             ))

      aug_open(target, 'Sysctl.lns') do |aug|
        expect(aug.match('net.ipv4.ip_forward').length).to eq(1)
        expect(aug.get('net.ipv4.ip_forward')).to eq('3')
        expect(aug.match("#comment[. = 'net.ipv4.ip_forward: updated via puppet']")).not_to eq([])
        expect(aug.match("#comment[. = 'net.ipv4.ip_forward: second managed comment']")).to eq([])
      end
    end

    # --- positive: comment-only change with duplicates ---

    it 'sets comment on duplicated key without changing value' do
      mock_sysctl_noop('net.ipv4.ip_forward', '0')

      apply!(Puppet::Type.type(:sysctl).new(
               name: 'net.ipv4.ip_forward',
               comment: 'new comment after dedup',
               target: target,
               provider: 'augeas',
             ))

      aug_open(target, 'Sysctl.lns') do |aug|
        expect(aug.match('net.ipv4.ip_forward').length).to eq(1)
        expect(aug.match("#comment[. = 'net.ipv4.ip_forward: new comment after dedup']")).not_to eq([])
        expect(aug.match("#comment[. = 'net.ipv4.ip_forward: second managed comment']")).to eq([])
      end
    end

    # --- positive: destroy removes all occurrences ---

    it 'removes all duplicate entries and managed comments on destroy via apply!' do
      mock_sysctl_noop('kernel.sysrq', '0')

      apply!(Puppet::Type.type(:sysctl).new(
               name: 'kernel.sysrq',
               ensure: 'absent',
               target: target,
               provider: 'augeas',
             ))

      aug_open(target, 'Sysctl.lns') do |aug|
        expect(aug.match('kernel.sysrq')).to eq([])
        expect(aug.match("#comment[. =~ regexp('kernel\\.sysrq:.*')]")).to eq([])
        # Other keys survive
        expect(aug.match('net.ipv4.ip_forward').length).to eq(2)
      end
    end

    it 'removes all duplicate entries and BOTH managed comments on destroy via apply!' do
      mock_sysctl_noop('net.ipv4.ip_forward', '0')

      apply!(Puppet::Type.type(:sysctl).new(
               name: 'net.ipv4.ip_forward',
               ensure: 'absent',
               target: target,
               provider: 'augeas',
             ))

      aug_open(target, 'Sysctl.lns') do |aug|
        expect(aug.match('net.ipv4.ip_forward')).to eq([])
        expect(aug.match("#comment[. =~ regexp('net\\.ipv4\\.ip_forward:.*')]")).to eq([])
        # Other keys survive
        expect(aug.match('kernel.sysrq').length).to eq(2)
      end
    end

    # --- negative: persist false must NOT clean up duplicates on disk ---

    it 'does not modify file when persist is false even with duplicates present' do
      expect(provider_class).to receive(:sysctl).with(['-e', 'net.ipv4.ip_forward']).and_return('net.ipv4.ip_forward=0')
      expect(provider_class).to receive(:sysctl).with('-n', 'net.ipv4.ip_forward').at_least(:once).and_return('0', '9')
      expect(provider_class).to receive(:sysctl).with('-w', 'net.ipv4.ip_forward=9')
      expect(provider_class).to receive(:sysctl).with(['-e', 'net.ipv4.ip_forward']).and_return('net.ipv4.ip_forward=9')

      apply!(Puppet::Type.type(:sysctl).new(
               name: 'net.ipv4.ip_forward',
               value: '9',
               target: target,
               provider: 'augeas',
               persist: false,
             ))

      aug_open(target, 'Sysctl.lns') do |aug|
        # Both entries must remain on disk (persist: false means no disk writes)
        expect(aug.match('net.ipv4.ip_forward').length).to eq(2)
      end
    end
  end

  context 'with floating orphaned managed comments and duplicates' do
    let(:tmptarget) { aug_fixture('duplicates_floating_comments') }
    let(:target) { tmptarget.path }

    it 'handles update cleanly despite floating managed comments' do
      mock_sysctl_update('net.ipv4.ip_forward', '0', '5')

      apply!(Puppet::Type.type(:sysctl).new(
               name: 'net.ipv4.ip_forward',
               value: '5',
               target: target,
               provider: 'augeas',
             ))

      aug_open(target, 'Sysctl.lns') do |aug|
        expect(aug.match('net.ipv4.ip_forward').length).to eq(1)
        expect(aug.get('net.ipv4.ip_forward')).to eq('5')
        # The real managed comment (immediately before the kept entry) survives
        expect(aug.match("#comment[. = 'net.ipv4.ip_forward: real managed comment']")).not_to eq([])
        # Floating comments are NOT removed (they're not preceding any entry)
        # This is expected - cleanup_duplicates only removes comments that
        # immediately precede a duplicate entry being deleted
        expect(aug.match("#comment[. = 'net.ipv4.ip_forward: orphaned managed comment with no entry below']")).not_to eq([])
      end
    end
  end

  context 'with triple duplicates' do
    let(:tmptarget) { aug_fixture('duplicates_triple') }
    let(:target) { tmptarget.path }

    it 'reduces three entries to one, preserves first comment, removes other two comments' do
      mock_sysctl_update('net.ipv4.ip_forward', '0', '5')

      apply!(Puppet::Type.type(:sysctl).new(
               name: 'net.ipv4.ip_forward',
               value: '5',
               target: target,
               provider: 'augeas',
             ))

      aug_open(target, 'Sysctl.lns') do |aug|
        expect(aug.match('net.ipv4.ip_forward').length).to eq(1)
        expect(aug.get('net.ipv4.ip_forward')).to eq('5')
        expect(aug.match("#comment[. = 'net.ipv4.ip_forward: alpha']")).not_to eq([])
        expect(aug.match("#comment[. = 'net.ipv4.ip_forward: beta']")).to eq([])
        expect(aug.match("#comment[. = 'net.ipv4.ip_forward: gamma']")).to eq([])
        # Other keys untouched
        expect(aug.get('net.ipv4.conf.default.rp_filter')).to eq('1')
        expect(aug.get('kernel.sysrq')).to eq('0')
      end
    end

    it 'removes all three entries on destroy via apply!' do
      mock_sysctl_noop('net.ipv4.ip_forward', '0')

      apply!(Puppet::Type.type(:sysctl).new(
               name: 'net.ipv4.ip_forward',
               ensure: 'absent',
               target: target,
               provider: 'augeas',
             ))

      aug_open(target, 'Sysctl.lns') do |aug|
        expect(aug.match('net.ipv4.ip_forward')).to eq([])
        expect(aug.match("#comment[. =~ regexp('net\\.ipv4\\.ip_forward:.*')]")).to eq([])
      end
    end
  end

  context 'with duplicates having unmanaged comments' do
    let(:tmptarget) { aug_fixture('duplicates_unmanaged') }
    let(:target) { tmptarget.path }

    it 'removes duplicates but preserves all unmanaged comments' do
      mock_sysctl_update('net.ipv4.ip_forward', '0', '4')

      apply!(Puppet::Type.type(:sysctl).new(
               name: 'net.ipv4.ip_forward',
               value: '4',
               target: target,
               provider: 'augeas',
             ))

      aug_open(target, 'Sysctl.lns') do |aug|
        expect(aug.match('net.ipv4.ip_forward').length).to eq(1)
        expect(aug.get('net.ipv4.ip_forward')).to eq('4')
        # All unmanaged comments survive (no key: prefix to match)
        expect(aug.match("#comment[. = 'Someone left notes here']")).not_to eq([])
        expect(aug.match("#comment[. = 'This was added by the ops team']")).not_to eq([])
        expect(aug.match("#comment[. = 'Override for the load balancer']")).not_to eq([])
      end
    end
  end

  context 'with duplicates having no comments, but comment_text is set to foo' do
    let(:tmptarget) { aug_fixture('duplicates_no_comments') }
    let(:target) { tmptarget.path }

    it 'removes duplicates and adds a comment to the first match' do
      mock_sysctl_update('net.ipv4.ip_forward', '0', '0')
      apply!(Puppet::Type.type(:sysctl).new(
               name: 'net.ipv4.ip_forward',
               value: '0',
               target: target,
               comment: 'foo',
               provider: 'augeas',
             ))
      aug_open(target, 'Sysctl.lns') do |aug|
        expect(aug.match('net.ipv4.ip_forward').length).to eq(1)
        expect(aug.get('net.ipv4.ip_forward')).to eq('0')
        expect(aug.match("#comment[. =~ regexp('net.ipv4.ip_forward:.*')]").length).to eq(1)
      end
    end
  end

  # Keys for VLAN interfaces carry a slash where the interface name has a dot,
  # e.g. bond0.1000 is written as net.ipv4.conf.bond0/1000.rp_filter. Augeas
  # needs the slash escaped in path expressions, and the Sysctl lens must be
  # able to parse it (Augeas 1.14.0 or later).
  describe '.aug_escape' do
    it 'escapes a slash in the middle of a key' do
      expect(provider_class.aug_escape('net.ipv4.conf.bond0/1000.rp_filter')).to eq('net.ipv4.conf.bond0\/1000.rp_filter')
    end

    it 'escapes every slash' do
      expect(provider_class.aug_escape('net/ipv4/conf')).to eq('net\/ipv4\/conf')
    end

    it 'leaves keys without a slash unchanged' do
      expect(provider_class.aug_escape('net.ipv4.ip_forward')).to eq('net.ipv4.ip_forward')
    end

    # instances builds a temporary resource without a name
    it 'treats a missing name as an empty string' do
      expect(provider_class.aug_escape(nil)).to eq('')
    end
  end

  context 'with a slash in the key' do
    let(:key) { 'net.ipv4.conf.bond0/1000.rp_filter' }
    # The key as it is written in an Augeas path expression
    let(:aug_key) { 'net.ipv4.conf.bond0\/1000.rp_filter' }
    let(:other_aug_key) { 'net.ipv4.conf.bond0\/1001.rp_filter' }

    context 'with empty file' do
      let(:tmptarget) { aug_fixture('empty') }
      let(:target) { tmptarget.path }

      it 'creates the entry' do
        mock_sysctl_update(key, '0', '1')

        apply!(Puppet::Type.type(:sysctl).new(
                 name: key,
                 value: '1',
                 target: target,
                 provider: 'augeas',
               ))

        augparse(target, 'Sysctl.lns', '
          { "net.ipv4.conf.bond0/1000.rp_filter" = "1" }
        ')

        aug_open(target, 'Sysctl.lns') do |aug|
          # An unescaped path would have created a nested node instead
          expect(aug.match('net.ipv4.conf.bond0')).to eq([])
        end
      end

      it 'creates the entry with a comment' do
        mock_sysctl_update(key, '0', '1')

        apply!(Puppet::Type.type(:sysctl).new(
                 name: key,
                 value: '1',
                 comment: 'VLAN 1000',
                 target: target,
                 provider: 'augeas',
               ))

        augparse(target, 'Sysctl.lns', '
          { "#comment" = "net.ipv4.conf.bond0/1000.rp_filter: VLAN 1000" }
          { "net.ipv4.conf.bond0/1000.rp_filter" = "1" }
        ')
      end
    end

    context 'with an existing entry' do
      let(:tmptarget) { aug_fixture('slash_key') }
      let(:target) { tmptarget.path }

      it 'lists instances with the full key and comment' do
        allow(provider_class).to receive(:target).and_return(target)

        inst = provider_class.instances.to_h do |p|
          [p.get(:name), { ensure: p.get(:ensure), value: p.get(:value), comment: p.get(:comment) }]
        end

        expect(inst).to include(key => { ensure: :present, value: '1', comment: 'VLAN 1000' })
        expect(inst).to include('net.ipv4.conf.bond0/1001.rp_filter' => { ensure: :present, value: '1', comment: :absent })
        # The key must not be cut at the slash
        expect(inst.keys).not_to include('1000.rp_filter')
      end

      it 'updates the value and leaves other entries alone' do
        mock_sysctl_update(key, '1', '0')

        apply!(Puppet::Type.type(:sysctl).new(
                 name: key,
                 value: '0',
                 target: target,
                 provider: 'augeas',
               ))

        aug_open(target, 'Sysctl.lns') do |aug|
          expect(aug.match(aug_key).length).to eq(1)
          expect(aug.get(aug_key)).to eq('0')
          expect(aug.get(other_aug_key)).to eq('1')
          expect(aug.get('kernel.sysrq')).to eq('0')
          expect(aug.match('net.ipv4.conf.bond0')).to eq([])
          expect(aug.match("#comment[. = '#{key}: VLAN 1000']")).not_to eq([])
        end
      end

      it 'makes no change when the value is already set' do
        mock_sysctl_noop(key, '1')

        apply!(Puppet::Type.type(:sysctl).new(
                 name: key,
                 value: '1',
                 apply: false,
                 target: target,
                 provider: 'augeas',
               ))

        aug_open(target, 'Sysctl.lns') do |aug|
          expect(aug.match(aug_key).length).to eq(1)
          expect(aug.get(aug_key)).to eq('1')
          expect(aug.match("#comment[. = '#{key}: VLAN 1000']").length).to eq(1)
        end

        expect(@logs.first).to be_nil
      end

      it 'changes the managed comment' do
        mock_sysctl_noop(key, '1')

        apply!(Puppet::Type.type(:sysctl).new(
                 name: key,
                 comment: 'VLAN 1000 uplink',
                 target: target,
                 provider: 'augeas',
               ))

        aug_open(target, 'Sysctl.lns') do |aug|
          expect(aug.match("#comment[. = '#{key}: VLAN 1000 uplink']").length).to eq(1)
          expect(aug.match("#comment[. = '#{key}: VLAN 1000']")).to eq([])
          expect(aug.get(aug_key)).to eq('1')
        end
      end

      it 'removes the managed comment' do
        mock_sysctl_noop(key, '1')

        apply!(Puppet::Type.type(:sysctl).new(
                 name: key,
                 comment: '',
                 target: target,
                 provider: 'augeas',
               ))

        aug_open(target, 'Sysctl.lns') do |aug|
          expect(aug.match("#comment[. = '#{key}: VLAN 1000']")).to eq([])
          expect(aug.match("#comment[. =~ regexp('VLAN interface settings.*')]")).not_to eq([])
          expect(aug.get(aug_key)).to eq('1')
        end
      end

      it 'deletes the entry and its managed comment only' do
        mock_sysctl_noop(key, '1')

        apply!(Puppet::Type.type(:sysctl).new(
                 name: key,
                 ensure: 'absent',
                 target: target,
                 provider: 'augeas',
               ))

        aug_open(target, 'Sysctl.lns') do |aug|
          expect(aug.match(aug_key)).to eq([])
          expect(aug.match("#comment[. = '#{key}: VLAN 1000']")).to eq([])
          expect(aug.get(other_aug_key)).to eq('1')
          expect(aug.get('kernel.sysrq')).to eq('0')
        end
      end
    end

    context 'with duplicate entries' do
      let(:tmptarget) { aug_fixture('slash_key_duplicates') }
      let(:target) { tmptarget.path }

      it 'removes the duplicate and its managed comment when updating' do
        mock_sysctl_update(key, '1', '0')

        apply!(Puppet::Type.type(:sysctl).new(
                 name: key,
                 value: '0',
                 target: target,
                 provider: 'augeas',
               ))

        aug_open(target, 'Sysctl.lns') do |aug|
          expect(aug.match(aug_key).length).to eq(1)
          expect(aug.get(aug_key)).to eq('0')
          expect(aug.match("#comment[. = '#{key}: first managed comment']")).not_to eq([])
          expect(aug.match("#comment[. = '#{key}: second managed comment']")).to eq([])
          expect(aug.get(other_aug_key)).to eq('1')
        end
      end

      it 'removes all entries and managed comments on destroy' do
        mock_sysctl_noop(key, '1')

        apply!(Puppet::Type.type(:sysctl).new(
                 name: key,
                 ensure: 'absent',
                 target: target,
                 provider: 'augeas',
               ))

        aug_open(target, 'Sysctl.lns') do |aug|
          expect(aug.match(aug_key)).to eq([])
          expect(aug.match("#comment[. =~ regexp('.*managed comment')]")).to eq([])
          expect(aug.get(other_aug_key)).to eq('1')
        end
      end
    end
  end

  context 'with broken file' do
    let(:tmptarget) { aug_fixture('broken') }
    let(:target) { tmptarget.path }

    it 'fails to load' do
      expect do
        apply!(Puppet::Type.type(:sysctl).new(
                 name: 'net.ipv4.ip_forward',
                 value: '1',
                 target: target,
                 provider: 'augeas',
               ))
      end.to raise_error(%r{target})
    end
  end
end
