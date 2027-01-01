# script/lab_seed.rb
# frozen_string_literal: true

require 'base64'
require 'zlib'

# Flat blue RGB square. Build it without a camera, metadata or an image library.
def chunk(kind, bytes)
  [bytes.bytesize].pack('N') + kind + bytes + [Zlib.crc32(kind + bytes)].pack('N')
end

def blue_square
  header = [64, 64, 8, 2, 0, 0, 0].pack('NNC5')
  pixels = ("\x00".b + ("\x20\x80\xff".b * 64)) * 64
  "\x89PNG\r\n\x1a\n".b + chunk('IHDR', header) +
    chunk('IDAT', Zlib.deflate(pixels)) + chunk('IEND', '')
end

def photo
  Base64.strict_encode64(blue_square).scan(/.{1,60}/).join("\n ")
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
