# 배포 압축 만들기: 한글 파일 이름에 UTF-8 표시(0x800)를 붙여야 Windows 탐색기에서 보임
# 사용: python3 make_zip.py <비상호출 폴더가 있는 곳> <만들 zip 경로>
import zipfile, os, sys
base, out = sys.argv[1], sys.argv[2]
os.chdir(base)
with zipfile.ZipFile(out, 'w', zipfile.ZIP_DEFLATED) as z:
    for dp, dn, fn in os.walk('비상호출'):
        dn.sort(); z.write(dp, dp + '/')
        for f in sorted(fn): z.write(os.path.join(dp, f), os.path.join(dp, f))
bad = [i.filename for i in zipfile.ZipFile(out).infolist() if any(ord(c) > 127 for c in i.filename) and not i.flag_bits & 0x800]
print('UTF-8 표시 없는 한글 이름:', bad or '없음')
