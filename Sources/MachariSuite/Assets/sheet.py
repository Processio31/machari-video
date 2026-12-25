"""Convert tables with the macOS Python standard library. Never evaluate formulas."""
import csv, io, json, re, sys, zipfile, posixpath
from xml.etree import ElementTree as XML
from xml.sax.saxutils import escape

def read(path):
    if not path.lower().endswith('.xlsx'):
        with open(path,encoding='utf-8-sig',newline='') as f:
            s=f.read(8_000_001)
            if len(s)>8_000_000: raise ValueError('Tableau trop volumineux')
            try: dialect=csv.Sniffer().sniff(s[:8192],delimiters=';,\t')
            except csv.Error: dialect='excel'
            return list(csv.reader(io.StringIO(s),dialect))[:3000]
    with zipfile.ZipFile(path) as z:
        def xml(name):
            if z.getinfo(name).file_size>20_000_000: raise ValueError('Tableau trop volumineux')
            raw=z.read(name)
            if b'<!DOCTYPE' in raw: raise ValueError('DTD non acceptée')
            return XML.fromstring(raw)
        def content(node):return ''.join(t.text or '' for t in node.iterfind('.//{*}t'))
        strings=[content(x) for x in xml('xl/sharedStrings.xml')] if 'xl/sharedStrings.xml' in z.namelist() else []
        sheet=xml('xl/workbook.xml').find('.//{*}sheet')
        rid=next(v for k,v in sheet.attrib.items() if k.endswith('}id'))
        target=next(n.get('Target') for n in xml('xl/_rels/workbook.xml.rels') if n.get('Id')==rid)
        table=xml(posixpath.normpath(posixpath.join('xl',target)).lstrip('/'))
        rows=[]
        for r in table.iterfind('.//{*}row'):
            values=[]
            for cell in r.findall('{*}c'):
                idx=0
                for c in re.match('[A-Z]+',cell.get('r')).group():idx=idx*26+ord(c)-64
                if idx>100:continue
                kind=cell.get('t')
                value=cell.findtext('{*}v','')
                if kind=='s':value=strings[int(value)]
                if kind=='inlineStr':value=content(cell)
                while len(values)<idx:values.append('')
                values[idx-1]=value
            if any(values):rows.append(values)
            if len(rows)>3000:raise ValueError('Plus de 3000 lignes')
        return rows

def write(path,rows):
    if path.lower().endswith('.csv'):
        with open(path,'w',encoding='utf-8-sig',newline='') as f:
            csv.writer(f,delimiter=';').writerows([["'"+v if v.lstrip().startswith(('=','+','-','@')) else v for v in row] for row in rows])
        return
    doc='http://schemas.openxmlformats.org/officeDocument/2006/relationships'
    pkg='http://schemas.openxmlformats.org/package/2006/relationships'
    main='http://schemas.openxmlformats.org/spreadsheetml/2006/main'
    def rel(kind,target):
        return f'<Relationships xmlns="{pkg}"><Relationship Id="rId1" Type="{doc}/{kind}" Target="{target}"/></Relationships>'
    with zipfile.ZipFile(path,'w',zipfile.ZIP_DEFLATED) as z:
        z.writestr('[Content_Types].xml','<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/><Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/></Types>')
        z.writestr('_rels/.rels',rel('officeDocument','xl/workbook.xml'))
        z.writestr('xl/workbook.xml',f'<workbook xmlns="{main}" xmlns:r="{doc}"><sheets><sheet name="Programme" sheetId="1" r:id="rId1"/></sheets></workbook>')
        z.writestr('xl/_rels/workbook.xml.rels',rel('worksheet','worksheets/sheet1.xml'))
        body=[]
        for i,row in enumerate(rows,1):
            cells=''.join(f'<c r="{chr(65+j)}{i}" t="inlineStr"><is><t xml:space="preserve">{escape(value)}</t></is></c>' for j,value in enumerate(row))
            body.append(f'<row r="{i}">{cells}</row>')
        z.writestr('xl/worksheets/sheet1.xml',f'<worksheet xmlns="{main}"><sheetData>{"".join(body)}</sheetData></worksheet>')

if __name__=='__main__':
    if len(sys.argv)==2: print(json.dumps(read(sys.argv[1])))
    else: write(sys.argv[1],json.load(open(sys.argv[2])))
