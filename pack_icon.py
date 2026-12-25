"""Pack already-rendered PNG resources into Apple ICNS chunks."""
import pathlib,struct,sys
folder=pathlib.Path(sys.argv[1])
def chunk(key,data):
    return struct.pack(">4sI",key.encode("ascii"),8+len(data))+data
icons=[]
for n,normal,retina in [(16,"icp4","ic11"),(32,"icp5","ic12"),(128,"ic07","ic13"),(256,"ic08","ic14"),(512,"ic09","ic10")]:
    for suffix,tag in [("",normal),("@2x",retina)]:
        data=(folder/f"icon_{n}x{n}{suffix}.png").read_bytes()
        assert data[:4]==b"\x89PNG"
        icons.append(chunk(tag,data))
pathlib.Path(sys.argv[2]).write_bytes(chunk("icns",b"".join(icons)))
