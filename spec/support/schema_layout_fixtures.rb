# spec/support/schema_layout_fixtures.rb
# frozen_string_literal: true

require 'sqlite3'

require_relative '../../script/lab_image'

# Deterministic synthetic Contacts databases for two observed schema layouts.
#
# :legacy mirrors the layout the parser was first written against: contacts
# are entity 14, groups entity 15, memberships in Z_ABCDCONTACTGROUP, dates in
# labelled ZABCDDATECOMPONENTS rows, and the messaging service in ZSERVICENAME.
#
# :v22_observed reproduces column names and entity numbers observed on a macOS
# AddressBook-v22 store on 2026-12-07 (schema only; every value is invented).
# Contacts are ABCDContact (22) and its sub-entity ABCDSubscribedContact (23);
# ABCDInfo (24) and CNCDContainer (25) rows also live in ZABCDRECORD and are
# not cards. Memberships are in Z_22PARENTGROUPS, group names in ZNAME, the
# messaging service in ZSERVICE, and the birthday on the record as Apple
# absolute time at noon UTC with ZBIRTHDAYYEAR 1604 meaning "no year".
# ZABCDDATECOMPONENTS has no ZOWNER or ZLABEL column in this layout; labelled
# dates such as anniversaries are ZABCDCONTACTDATE rows owned through ZOWNER,
# stored the same way as the birthday with ZDATEYEAR 1604 meaning "no year".
module SchemaLayoutFixtures
  APPLE_EPOCH = Time.utc(2001, 1, 1)

  def self.build(path, layout)
    SQLite3::Database.new(path) { |db| send(:"build_#{layout}", db) }
  end

  def self.apple_noon(year, month, day)
    Time.utc(year, month, day, 12) - APPLE_EPOCH
  end

  def self.create(db, table, columns)
    db.execute("CREATE TABLE #{table} (#{columns.join(', ')})")
  end

  def self.primary_keys(db, entities)
    create(db, 'Z_PRIMARYKEY', %w[Z_ENT Z_NAME Z_SUPER Z_MAX])
    entities.each { |row| db.execute('INSERT INTO Z_PRIMARYKEY VALUES (?, ?, ?, 0)', row) }
  end

  def self.build_legacy(db)
    primary_keys(db, [[13, 'ABCDRecord', 0], [14, 'ABCDContact', 13], [15, 'ABCDGroup', 13]])
    create(db, 'ZABCDRECORD', %w[Z_PK Z_ENT ZFIRSTNAME ZLASTNAME])
    create(db, 'ZABCDMESSAGINGADDRESS', %w[ZOWNER ZADDRESS ZLABEL ZSERVICENAME])
    create(db, 'ZABCDDATECOMPONENTS', %w[ZOWNER ZYEAR ZMONTH ZDAY ZLABEL])
    create(db, 'Z_ABCDCONTACTGROUP', %w[Z_CONTACT Z_GROUP])
    db.execute("INSERT INTO ZABCDRECORD VALUES (1, 14, 'Ada', 'Example')")
    db.execute("INSERT INTO ZABCDRECORD VALUES (2, 15, 'Book Club', NULL)")
    db.execute("INSERT INTO ZABCDMESSAGINGADDRESS VALUES (1, 'ada.example', 'Work', 'Jabber')")
    db.execute("INSERT INTO ZABCDDATECOMPONENTS VALUES (1, 1990, 3, 14, '_$!<Birthday>!$_')")
    db.execute('INSERT INTO Z_ABCDCONTACTGROUP VALUES (1, 2)')
  end

  def self.build_v22_observed(db)
    primary_keys(db, [[17, 'ABCDRecord', 0], [18, 'ABCDAbstractGroup', 17], [19, 'ABCDGroup', 18],
                      [22, 'ABCDContact', 17], [23, 'ABCDSubscribedContact', 22],
                      [24, 'ABCDInfo', 17], [25, 'CNCDContainer', 17]])
    create_v22_tables(db)
    seed_v22(db)
  end

  # Synthetic subset of the Contacts 14.0 (2695.500.71) lab observation.
  def self.build_v22_thumbnail(db)
    build_v22_observed(db)
    db.execute('DELETE FROM ZABCDDATECOMPONENTS')
    db.execute('ALTER TABLE ZABCDRECORD ADD COLUMN ZIMAGEDATA BLOB')
    db.execute('ALTER TABLE ZABCDRECORD ADD COLUMN ZTHUMBNAILIMAGEDATA BLOB')
    thumbnail = SQLite3::Blob.new("\x01".b + LabImage.blue_square)
    db.execute('UPDATE ZABCDRECORD SET ZTHUMBNAILIMAGEDATA = ? WHERE Z_PK = 1', [thumbnail])
  end

  def self.create_v22_tables(db) # rubocop:disable Metrics/MethodLength
    create(db, 'ZABCDRECORD', %w[Z_PK Z_ENT ZFIRSTNAME ZLASTNAME ZNAME ZORGANIZATION
                                 ZBIRTHDAY ZBIRTHDAYYEAR ZCREATIONDATE ZMODIFICATIONDATE])
    create(db, 'ZABCDEMAILADDRESS', %w[Z_PK ZOWNER Z22_OWNER ZADDRESS ZADDRESSNORMALIZED ZLABEL])
    create(db, 'ZABCDPHONENUMBER', %w[Z_PK ZOWNER Z22_OWNER ZFULLNUMBER ZLABEL])
    create(db, 'ZABCDPOSTALADDRESS',
           %w[Z_PK ZOWNER Z22_OWNER ZCITY ZCOUNTRYNAME ZLABEL ZSTATE ZSTREET ZZIPCODE])
    create(db, 'ZABCDURLADDRESS', %w[Z_PK ZOWNER Z22_OWNER ZLABEL ZURL])
    create(db, 'ZABCDNOTE', %w[Z_PK ZCONTACT Z22_CONTACT ZTEXT])
    create(db, 'ZABCDRELATEDNAME', %w[Z_PK ZOWNER Z22_OWNER ZLABEL ZNAME])
    create(db, 'ZABCDSOCIALPROFILE', %w[Z_PK ZOWNER Z22_OWNER ZSERVICENAME ZUSERNAME])
    create(db, 'ZABCDMESSAGINGADDRESS', %w[Z_PK ZOWNER Z22_OWNER ZSERVICE ZADDRESS ZLABEL])
    create(db, 'ZABCDDATECOMPONENTS', %w[Z_PK Z_ENT Z_OPT ZDAY ZERA ZIOSLEGACYIDENTIFIER ZISLEAPMONTH
                                         ZMONTH ZYEAR ZCONTACT Z22_CONTACT ZCALENDARIDENTIFIER ZUNIQUEID])
    create(db, 'Z_18PARENTGROUPS', %w[Z_18CHILDGROUPS Z_19PARENTGROUPS])
    create(db, 'ZABCDCONTACTDATE', %w[Z_PK Z_ENT Z_OPT ZDATEYEAR ZIOSLEGACYIDENTIFIER ZISPRIMARY ZISPRIVATE
                                      ZORDERINGINDEX ZOWNER Z22_OWNER ZDATE ZDATEYEARLESS ZLABEL ZUNIQUEID])
    create(db, 'Z_22PARENTGROUPS', %w[Z_22CONTACTS Z_19PARENTGROUPS1])
  end

  def self.seed_v22(db) # rubocop:disable Metrics/MethodLength
    insert_record(db, 1, 22, first: 'Ada', last: 'Example', birthday: apple_noon(1990, 3, 14), year: 1990)
    insert_record(db, 2, 23, first: 'Bea', last: 'Sample', birthday: apple_noon(1604, 7, 4), year: 1604)
    insert_record(db, 3, 19, name: 'Book Club')
    insert_record(db, 4, 24)
    insert_record(db, 5, 25, name: 'Card')
    db.execute("INSERT INTO ZABCDEMAILADDRESS VALUES (1, 1, 1, 'Ada@Example.test', 'ada@example.test', " \
               "'_$!<Home>!$_')")
    db.execute("INSERT INTO ZABCDMESSAGINGADDRESS VALUES (1, 1, 1, 'iMessage', 'ada.example', '_$!<Home>!$_')")
    db.execute('INSERT INTO ZABCDDATECOMPONENTS (Z_PK, Z_ENT, ZDAY, ZMONTH, ZYEAR, ZCONTACT) ' \
               'VALUES (1, 8, 4, 2, 2001, 1)')
    seed_contact_dates(db)
    db.execute('INSERT INTO Z_22PARENTGROUPS VALUES (1, 3)')
  end

  def self.seed_contact_dates(db)
    [[1, 1, apple_noon(2015, 6, 20), 2015, '_$!<Anniversary>!$_'],
     [2, 2, apple_noon(1604, 9, 1), 1604, 'First Met'],
     [3, 2, nil, nil, '_$!<Other>!$_']].each do |row|
      db.execute('INSERT INTO ZABCDCONTACTDATE (Z_PK, Z_ENT, ZOWNER, ZDATE, ZDATEYEAR, ZLABEL) ' \
                 'VALUES (?, 4, ?, ?, ?, ?)', row)
    end
  end

  def self.insert_record(db, record_id, entity, first: nil, last: nil, name: nil, birthday: nil, year: nil) # rubocop:disable Metrics/ParameterLists
    db.execute('INSERT INTO ZABCDRECORD (Z_PK, Z_ENT, ZFIRSTNAME, ZLASTNAME, ZNAME, ZBIRTHDAY, ZBIRTHDAYYEAR) ' \
               'VALUES (?, ?, ?, ?, ?, ?, ?)', [record_id, entity, first, last, name, birthday, year])
  end
end
