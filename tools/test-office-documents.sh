#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")/.."
root="${MISSIONX_TEST_ROOT:-build/office-document-tests}"
mkdir -p "$root"
swiftc -swift-version 5 -warnings-as-errors -Wwarning DeprecatedDeclaration -parse-as-library Sources/OfficeApp.swift Sources/OfficeDocuments.swift Tests/OfficeDocumentsTests.swift -o "$root/OfficeDocumentsTests"
fixtures="$(mktemp -d "$root/files.XXXXXX")"
"$root/OfficeDocumentsTests" "$fixtures"
python3 - "$fixtures" <<'PY'
import os,sys,zipfile,xml.etree.ElementTree as ET
from pathlib import Path
root=Path(sys.argv[1])
count=0
for file in root.iterdir():
    with zipfile.ZipFile(file) as z:
        assert z.testzip() is None
        for name in z.namelist():
            if name.endswith('/'): continue
            ET.fromstring(z.read(name));count+=1
            assert '..' not in name
        for name in z.namelist():
            if not name.endswith('.rels'): continue
            base=Path() if name=='_rels/.rels' else Path(name).parent.parent
            for rel in ET.fromstring(z.read(name)):
                assert os.path.normpath(base/rel.attrib['Target']) in z.namelist()
        if file.suffix=='.xlsx':
            xml=z.read('xl/worksheets/sheet1.xml')
            assert b'<f>' not in xml and b'=2+2' in xml
            sheet=ET.fromstring(xml)
            ns={'s':'http://schemas.openxmlformats.org/spreadsheetml/2006/main'}
            assert [e.text for e in sheet.findall('.//s:t',ns)]==['Name','Value','item, one','=2+2','雪','@SUM(A1)']
        if file.suffix=='.pptx':
            ns={'a':'http://schemas.openxmlformats.org/drawingml/2006/main',
                'p':'http://schemas.openxmlformats.org/presentationml/2006/main'}
            theme=ET.fromstring(z.read('ppt/theme/theme1.xml'))
            elems=theme.find('a:themeElements',ns)
            assert len(elems.find('a:clrScheme',ns))==12
            assert len(elems.find('a:fontScheme',ns))==2
            for name in ['fillStyleLst','lnStyleLst','effectStyleLst','bgFillStyleLst']:
                assert len(elems.find('a:fmtScheme/a:'+name,ns))==3
            masterrels=ET.fromstring(z.read('ppt/slideMasters/_rels/slideMaster1.xml.rels'))
            assert any(r.attrib['Type'].endswith('/theme') and r.attrib['Target']=='../theme/theme1.xml' for r in masterrels)
            ct=ET.fromstring(z.read('[Content_Types].xml'))
            assert any(e.attrib.get('PartName')=='/ppt/theme/theme1.xml' and e.attrib.get('ContentType')=='application/vnd.openxmlformats-officedocument.theme+xml' for e in ct)
            presentation=ET.fromstring(z.read('ppt/presentation.xml'))
            assert len(presentation.find('p:sldIdLst',ns))==(1 if file.name=='blank.pptx' else 2)
        if file.suffix=='.docx':
            assert b'compatibilityMode' in z.read('word/settings.xml') and b'w:val="15"' in z.read('word/settings.xml')
            assert b'settings.xml' in z.read('word/_rels/document.xml.rels')
            xml=z.read('word/document.xml')
            assert b'&amp;' in xml and b'&lt;tag&gt;' in xml and b'\x01' not in xml
print(f'{count} XML parts parsed, relationship targets verified, literal spreadsheet values and PowerPoint theme structure verified')
print(f'Fixtures: {root}')
PY
