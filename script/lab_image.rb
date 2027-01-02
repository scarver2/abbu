# script/lab_image.rb
# frozen_string_literal: true

require 'zlib'

module LabImage
  module_function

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
end
