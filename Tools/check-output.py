"""Loopback-only verification for the program encoder. No credentials or external destination."""
import json, math, socket, struct, subprocess, sys, tempfile, time
from pathlib import Path

def probe(file):
    streams = json.loads(subprocess.check_output(["ffprobe","-v","error","-show_streams","-of","json",str(file)]))["streams"]
    assert {s["codec_name"] for s in streams} >= {"aac","h264"}
    video = next(s for s in streams if s["codec_name"] == "h264")
    print(file.name, video["width"], video["height"], video["avg_frame_rate"])
    pcm = subprocess.check_output(["ffmpeg","-v","error","-i",str(file),"-vn","-f","s16le","-ac","1","-"])
    assert max(n for n, in struct.iter_unpack("<h",pcm)) > 100

with tempfile.TemporaryDirectory() as tmp:
    root = Path(tmp)
    with socket.socket() as sock:
        sock.bind(("127.0.0.1",0))
        port = sock.getsockname()[1]
    addr = f"rtmp://127.0.0.1:{port}/machari/loopback"
    remote, local = root/"received.mkv",root/"recording.mp4"
    receiver = subprocess.Popen(["ffmpeg","-nostdin","-loglevel","fatal","-listen","1","-timeout","10","-i",addr,"-c","copy",str(remote)])
    time.sleep(0.5)
    jobs = []
    for fmt,h,dest in [("flv",720,addr),("mp4",360,str(local))]:
        proc = subprocess.Popen([sys.argv[1],str(h),"25","3000","2","44100","2","128","1","libx264","high","ultrafast",fmt,"run"],stdin=subprocess.PIPE,stdout=subprocess.PIPE)
        proc.stdin.write((dest+"\n").encode())
        proc.stdin.flush()
        jobs.append((proc,h))
    for i in range(50):
        pcm = b"".join(struct.pack("<ff",*(2*[0.05*math.sin(2*math.pi*j/48)])) for j in range(1920))
        for proc,h in jobs:
            proc.stdin.write(struct.pack("<QI",i,1920))
            proc.stdin.write(bytes([50+i*3,110,220-i*3,255])*(h*(h*16//9)))
            proc.stdin.write(pcm)
    for proc,h in jobs:
        proc.stdin.close()
        assert proc.wait(timeout=12) == 0
        assert proc.stdout.read().strip().splitlines()[-1].startswith(b"50 ")
    receiver.wait(timeout=15)
    probe(local)
    probe(remote)
