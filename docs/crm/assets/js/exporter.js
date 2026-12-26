/**
 * CARAK CRM - CSV & True XLSX Exporter (SheetJS v0.18.5 + UTF-8 BOM CSV)
 */

function triggerDownload(blob, filename) {
  const url = URL.createObjectURL(blob);
  const a = document.createElement('a');
  a.href = url;
  a.download = filename;
  document.body.appendChild(a);
  a.click();
  a.remove();
  URL.revokeObjectURL(url);
}

export function exportToCSV(filename, headers, rows) {
  const csvEscape = (val) => {
    const str = val === null || val === undefined ? '' : String(val);
    const safe = /^[=+\-@\t\r]/.test(str) ? `'${str}` : str;
    return `"${safe.replace(/"/g, '""')}"`;
  };

  const lines = [
    headers.map(csvEscape).join(','),
    ...rows.map((r) => r.map(csvEscape).join(',')),
  ];

  const blob = new Blob(['\uFEFF' + lines.join('\r\n')], {
    type: 'text/csv;charset=utf-8;',
  });
  triggerDownload(blob, filename.endsWith('.csv') ? filename : `${filename}.csv`);
}

export function exportToExcel(filename, headers, rows, sheetName = 'CARAK_CRM') {
  const outName = filename.endsWith('.xlsx') ? filename : `${filename.replace(/\.xls$/, '')}.xlsx`;

  if (window.XLSX && typeof window.XLSX.utils?.aoa_to_sheet === 'function') {
    const safeRows = rows.map((r) =>
      r.map((cell) => {
        const str = cell === null || cell === undefined ? '' : cell;
        return typeof str === 'string' && /^[=+\-@\t\r]/.test(str) ? `'${str}` : str;
      })
    );
    const ws = window.XLSX.utils.aoa_to_sheet([headers, ...safeRows]);
    const wb = window.XLSX.utils.book_new();
    window.XLSX.utils.book_append_sheet(wb, ws, sheetName.slice(0, 31));
    window.XLSX.writeFile(wb, outName);
    return;
  }

  throw new Error('مكتبة SheetJS (XLSX) غير محملة في الصفحة.');
}
