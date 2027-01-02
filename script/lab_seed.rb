# script/lab_seed.rb
# frozen_string_literal: true

require 'base64'
require_relative 'lab_image'

def photo
  Base64.strict_encode64(LabImage.blue_square).scan(/.{1,60}/).join("\n ")
end

cards = <<~VCARD
  BEGIN:VCARD
  VERSION:3.0
  N:Test;Zoë;;;
  FN:Zoë Test
  EMAIL;TYPE=HOME:zoe@example.invalid
  item1.EMAIL:lab@example.invalid
  item1.X-ABLabel:Atelier
  TEL;TYPE=CELL:+12025550123
  TEL;TYPE=WORK:+12025550124
  BDAY:2000-02-29
  item2.X-ABDATE:2020-03-04
  item2.X-ABLabel:Launch
  NOTE:雪 and café
  PHOTO;ENCODING=b;TYPE=PNG:#{photo}
  END:VCARD
  BEGIN:VCARD
  VERSION:3.0
  N:Example;Lee;;;
  FN:Lee Example
  END:VCARD
VCARD

$stdout.binmode.write(cards.gsub("\n", "\r\n"))
