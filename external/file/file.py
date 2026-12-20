import os
import sys

# initial variable setting
file_path = os.path.abspath(__file__)
dir_path = os.path.dirname(file_path)

block_size = 512                    # bytes per block
header_size = 4                     # tag (block index), 32 bit little endian
total_size = block_size+header_size
img_path = os.path.join(dir_path,"data","img.bin")
if not os.path.exists(img_path):
    open(img_path, "wb").close()
img_file = open(img_path, mode="r+b")

tag_map = dict()                    # tag -> location of the record in img.bin
end_location = 0                    # where the next new record is appended

# fill tag_map: img.bin is a list of records [tag:4][data:512]
# a partial record at the end of the file is ignored (overwritten by the next new block)
def getTag():
    global end_location

    location = 0
    while True:
        img_file.seek(location)
        record = img_file.read(total_size)
        if len(record) < total_size:
            break
        tag = int.from_bytes(record[0:header_size], byteorder="little")
        tag_map[tag] = location
        location += total_size
    end_location = location

def readBlock(tag: int) -> bytes:
    location = tag_map.get(tag)
    if location is None:
        return bytes(block_size)

    img_file.seek(location + header_size)
    return img_file.read(block_size)

def writeBlock(tag: int, data: bytes):
    global end_location

    location = tag_map.get(tag)
    if location is None:
        location = end_location
        tag_map[tag] = location
        end_location += total_size

    data_w = tag.to_bytes(header_size, byteorder="little") + bytes(data[0:block_size]).ljust(block_size, b"\0")

    img_file.seek(location)
    img_file.write(data_w)
    img_file.flush()                # Digital kills this process on stop: never leave data in the buffer

getTag()

# Digital sends/expects every port LSB first, ports in declaration order.
# input:  d0..d15:64, update:1, slice:2, index:32, read:1, write:1
# output: o0..o15:64
# one slice = 16 x 64 bit = 128 bytes, 4 slices = one 512 byte block.
# slice s holds bytes s*128 .. s*128+127; d0/o0 = the first 8 bytes, little endian
# (bit i of the slice string = bit i%8 of byte i//8).
slice_bits = 64*16
slice_bytes = slice_bits//8

def toInt(bits: str) -> int:
    # LSB first, a floating input ('Z') counts as 0
    value = 0
    for i, c in enumerate(bits):
        if c == "1":
            value |= 1 << i
    return value

def bitsToBytes(bits: str) -> bytes:
    return bytes(toInt(bits[i*8:i*8+8]) for i in range(len(bits)//8))

def bytesToBits(data: bytes) -> str:
    return "".join(f"{b:08b}"[::-1] for b in data)

in_buff = bytearray(block_size)     # block being assembled for write
out_buff = bytes(block_size)        # last block read
for line in sys.stdin:
    line = line.strip()

    update = line[slice_bits] == "1"
    slice_no = toInt(line[slice_bits+1:slice_bits+3])
    index = toInt(line[slice_bits+3:slice_bits+35])
    read = line[slice_bits+35] == "1"
    write = line[slice_bits+36] == "1"

    start = slice_no*slice_bytes
    if update:
        in_buff[start:start+slice_bytes] = bitsToBytes(line[0:slice_bits])

    if read:
        out_buff = readBlock(index)
    elif write:
        writeBlock(index, in_buff)

    out = bytesToBits(out_buff[start:start+slice_bytes])
    sys.stdout.write("Digital:" + out + "\n")
    sys.stdout.flush()
