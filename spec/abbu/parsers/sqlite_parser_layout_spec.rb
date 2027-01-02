# spec/abbu/parsers/sqlite_parser_layout_spec.rb
# frozen_string_literal: true

require 'digest'
require 'fileutils'
require 'stringio'
require 'tmpdir'

require_relative '../../support/schema_layout_fixtures'

RSpec.describe Abbu::Parsers::SqliteParser do
  def with_store(layout)
    Dir.mktmpdir do |dir|
      db_path = File.join(dir, 'AddressBook-v22.abcddb')
      SchemaLayoutFixtures.build(db_path, layout)
      yield dir, db_path
    end
  end

  context 'with the legacy layout' do
    it 'resolves contacts, groups, dates and messaging services' do
      with_store(:legacy) do |dir, _db_path|
        store = Abbu.open_live(dir)
        contact = store.contacts.first

        expect(store.contacts.map(&:full_name)).to eq(['Ada Example'])
        expect(contact.groups).to eq(['Book Club'])
        expect(contact.instant_messages).to eq([{ address: 'ada.example', service: 'Jabber',
                                                  label: 'Work', raw_label: 'Work' }])
        expect(contact.birthday).to include(year: 1990, month: 3, day: 14, raw_label: '_$!<Birthday>!$_')
        expect(store.diagnostics.filter_map { |d| d.context[:columns] }).to eq([])
      end
    end
  end

  context 'with the 2026 AddressBook-v22 layout' do
    it 'keeps only ABCDContact entities and their sub-entities' do
      with_store(:v22_observed) do |dir, _db_path|
        names = Abbu.open_live(dir).contacts.map(&:full_name)

        expect(names).to eq(['Ada Example', 'Bea Sample'])
      end
    end

    it 'reads the messaging service from ZSERVICE' do
      with_store(:v22_observed) do |dir, _db_path|
        contact = Abbu.open_live(dir).contacts.first

        expect(contact.instant_messages).to eq([{ address: 'ada.example', service: 'iMessage',
                                                  label: 'Home', raw_label: '_$!<Home>!$_' }])
        expect(contact.emails).to eq([{ address: 'ada@example.test', label: 'Home', raw_label: '_$!<Home>!$_' }])
      end
    end

    it 'reads record birthdays and treats year 1604 as yearless' do
      with_store(:v22_observed) do |dir, _db_path|
        ada, bea = Abbu.open_live(dir).contacts

        expect(ada.birthday).to eq({ year: 1990, month: 3, day: 14, label: 'Birthday', raw_label: nil })
        expect(bea.birthday).to eq({ year: nil, month: 7, day: 4, label: 'Birthday', raw_label: nil })
      end
    end

    it 'reads labelled ZABCDCONTACTDATE rows into dates and the anniversary' do
      with_store(:v22_observed) do |dir, _db_path|
        ada, bea = Abbu.open_live(dir).contacts
        anniversary = { year: 2015, month: 6, day: 20, label: 'Anniversary', raw_label: '_$!<Anniversary>!$_' }

        expect(ada.dates).to eq([anniversary])
        expect(ada.anniversary).to eq(anniversary)
        expect(bea.dates).to eq([{ year: nil, month: 9, day: 1, label: 'First Met', raw_label: 'First Met' }])
        expect(bea.anniversary).to be_nil
      end
    end

    it 'records a diagnostic when ZABCDCONTACTDATE lacks a column it reads' do
      with_store(:v22_observed) do |dir, db_path|
        SQLite3::Database.new(db_path) { |db| db.execute('ALTER TABLE ZABCDCONTACTDATE DROP COLUMN ZDATE') }
        store = Abbu.open_live(dir)

        expect(store.contacts.map(&:dates)).to eq([[], []])
        expect(store.diagnostics.map { |d| d.context[:columns] }).to include(['ZDATE'])
      end
    end

    it 'round-trips the observed anniversary label through vCard export' do
      with_store(:v22_observed) do |dir, _db_path|
        io = StringIO.new
        Abbu::Exporters::VcardExporter.new(Abbu.open_live(dir).contacts.first(1)).write_to(io)

        expect(io.string).to match(/X-ABDATE.*:2015-06-20/)
        expect(io.string).to include('_$!<Anniversary>!$_')
      end
    end

    it 'resolves group memberships through the entity-numbered join table' do
      with_store(:v22_observed) do |dir, _db_path|
        store = Abbu.open_live(dir)

        expect(store.contacts.map(&:groups)).to eq([['Book Club'], []])
        expect(store.groups.map(&:name)).to eq(['Book Club'])
      end
    end

    it 'reads labelled dates strictly when the observed v22 component table is empty' do
      with_store(:v22_observed) do |dir, path|
        SQLite3::Database.new(path) { |db| db.execute('DELETE FROM ZABCDDATECOMPONENTS') }
        archive = Abbu.open(dir, strict: true)

        expect(archive.contacts.first.anniversary).to include(year: 2015, month: 6, day: 20)
        expect(archive.diagnostics).to be_empty
      end
    end

    it 'leaves the prefixed Contacts 14 thumbnail unresolved when the full image is absent' do
      with_store(:v22_thumbnail) do |dir, path|
        before = Digest::SHA256.file(path).hexdigest
        SQLite3::Database.new(path, readonly: true) do |db|
          full, thumbnail = db.get_first_row('SELECT ZIMAGEDATA, ZTHUMBNAILIMAGEDATA FROM ZABCDRECORD WHERE Z_PK = 1')
          expect(full).to be_nil
          expect(thumbnail).to eq("\x01".b + LabImage.blue_square)
        end

        contacts = Abbu.open(dir, strict: true).contacts
        expect(contacts.map(&:full_name)).to eq(['Ada Example', 'Bea Sample'])
        expect(contacts.map(&:image_path)).to eq([nil, nil])
        expect(Digest::SHA256.file(path).hexdigest).to eq(before)
      end
    end

    it 'records one diagnostic for date components without owner or label columns' do
      with_store(:v22_observed) do |dir, _db_path|
        store = Abbu.open_live(dir)
        store.contacts

        expect(store.diagnostics.map(&:to_h)).to contain_exactly(
          include(category: :missing_optional_data, message: 'Optional SQLite columns are unavailable',
                  context: { table: 'ZABCDDATECOMPONENTS', columns: %w[ZOWNER ZLABEL] })
        )
      end
    end

    it 'streams the same contacts without changing the database bytes' do
      with_store(:v22_observed) do |dir, db_path|
        before = Digest::SHA256.file(db_path).hexdigest

        streamed = Abbu.open_live(dir).each_contact.map(&:full_name)

        expect(streamed).to eq(['Ada Example', 'Bea Sample'])
        expect(Digest::SHA256.file(db_path).hexdigest).to eq(before)
      end
    end
  end

  context 'with entity metadata but no membership join' do
    it 'reports the missing membership table' do
      with_store(:v22_observed) do |dir, db_path|
        SQLite3::Database.new(db_path) { |db| db.execute('DROP TABLE Z_22PARENTGROUPS') }
        store = Abbu.open_live(dir)

        expect(store.contacts.map(&:groups)).to eq([[], []])
        expect(store.diagnostics.map { |d| d.context[:table] }).to include('Z_ABCDCONTACTGROUP')
      end
    end
  end

  context 'with group records lacking both name columns' do
    it 'keeps the membership with a nil name' do
      with_store(:legacy) do |dir, db_path|
        SQLite3::Database.new(db_path) do |db|
          db.execute('ALTER TABLE ZABCDRECORD RENAME COLUMN ZFIRSTNAME TO ZGIVEN')
        end

        expect(Abbu.open_live(dir).contacts.first.group_memberships).to eq([{ record_id: 2, name: nil }])
      end
    end
  end

  context 'with a primary key table lacking the contact entity' do
    it 'falls back to excluding legacy group entities' do
      with_store(:legacy) do |dir, db_path|
        SQLite3::Database.new(db_path) { |db| db.execute("DELETE FROM Z_PRIMARYKEY WHERE Z_NAME = 'ABCDContact'") }

        expect(Abbu.open_live(dir).contacts.map(&:full_name)).to eq(['Ada Example'])
      end
    end
  end
end
