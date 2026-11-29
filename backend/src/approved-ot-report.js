import {renderLateReport} from './late-report-export.js';
const key=value=>String(value??'').trim().toUpperCase();
const monthlyTarget = 26 * 9 * 60;
const nonWorkedStatuses = new Set([
  'MC', 'MEDICAL LEAVE', 'PL', 'AL', 'EL', 'ABSENT',
  'UL', 'UL-UNPAID', 'UNPAID', 'UNPAID LEAVE',
]);

function netWorkMinutes(row) {
  if (row.is_unpaid || nonWorkedStatuses.has(key(row.status))) return 0;
  const breaks = Math.max(0, Math.round(Number(row.break_minutes) || 0));
  const duration = String(row.work_duration ?? '').trim();
  const clock = /^(\d+):(\d+)$/.exec(duration);
  const legacyGross = clock
    ? Number(clock[1]) * 60 + Number(clock[2])
    : Math.round(Number(duration.replaceAll(',', '')) * 60) || 0;
  const savedNet = Math.round(Number(row.net_working_minutes) || 0);
  const gross = Number(row.work_minutes) > 0
    ? Math.round(Number(row.work_minutes))
    : legacyGross > 0 ? legacyGross : savedNet > 0 ? savedNet + breaks : 0;
  return Math.min(1440, Math.max(0, gross - Math.max(60, breaks)));
}

export function buildApprovedOtReport(rows, {
  year, month, branchId = '', staffScope = '', employeeIds = null,
} = {}) {
  const prefix = `${year}-${String(month).padStart(2, '0')}-`;
  const seen = new Set();
  const employees = new Map();
  for (const row of rows) {
    const id = key(row.employee_id);
    const date = String(row.attendance_date ?? '').slice(0, 10);
    if (!id || !date.startsWith(prefix) || (employeeIds && !employeeIds.has(id))) continue;
    const foreign = /FRN|FOREIGN/.test(key(row.address));
    if (staffScope === 'local' && foreign || staffScope === 'foreign' && !foreign) continue;
    const identity = `${id}|${date}`;
    if (seen.has(identity)) continue;
    seen.add(identity);
    const current = employees.get(id) ?? {
      employee_id: id, name: row.name ?? id, worked: 0, approved: 0,
      selected: !branchId, basic: row.basic_salary == null ? NaN : Number(row.basic_salary),
    };
    current.selected ||= key(row.branch_id) === key(branchId);
    const worked = netWorkMinutes(row);
    current.worked += worked;
    current.approved += Math.min(worked, Math.max(0, Math.round(Number(row.approved_ot_minutes) || 0)));
    employees.set(id, current);
  }
  return [...employees.values()].filter(row => row.selected && row.worked > monthlyTarget)
    .map(({employee_id, name, worked, approved, basic}) => {
      const eligible = worked - monthlyTarget;
      const payable = Math.min(eligible, approved);
      return {
        employee_id, name, net_work_hours: worked / 60,
        eligible_minutes: eligible, eligible_hours: eligible / 60,
        pending_minutes: eligible - payable,
        approved_minutes: payable, approved_hours: payable / 60,
        ot_amount: Number.isFinite(basic) && basic >= 0
          ? Math.round(payable / 60 * basic / 234 * 10) / 10 : null,
      };
    })
    .sort((a, b) => String(a.name).localeCompare(String(b.name)) || a.employee_id.localeCompare(b.employee_id));
}

export function installApprovedOtReportApi(app,{authenticate,pool,renderExport=renderLateReport}) {
  app.get('/api/attendance/approved-ot-report',authenticate,async(req,res)=>{
    const scope=req.auth?.app_metadata?.staff_scope??'';
    if(key(req.user?.role)!=='ADMIN'||req.auth?.app_metadata?.is_reviewer||scope==='requests')
      return res.status(403).json({ok:false,message:'Administrator access required.'});
    const year=Number(req.query.year),month=Number(req.query.month),branchId=String(req.query.branch_id??'').trim(),format=String(req.query.format??'');
    if(!Number.isInteger(year)||year<2000||year>2100||!Number.isInteger(month)||month<1||month>12||branchId.length>100||!['','pdf'].includes(format))
      return res.status(400).json({ok:false,message:'Invalid OT report selection.'});
    let employeeIds=null;
    try{if(req.query.employees!=null){const ids=JSON.parse(String(req.query.employees));
      if(!Array.isArray(ids)||ids.length>1000||ids.some(id=>typeof id!=='string'||id.length>100))throw Error();
      employeeIds=new Set(ids.map(key));}}
    catch{return res.status(400).json({ok:false,message:'Invalid employee selection.'});}
    try{
      const start=`${year}-${String(month).padStart(2,'0')}-01`;
      const [source,branchRows]=await Promise.all([
        pool.query(`SELECT a.employee_id,a.attendance_date::text,a.branch_id,a.approved_ot_minutes,e.name,
          a.work_minutes,a.work_duration,a.break_minutes,a.net_working_minutes,a.status,a.is_unpaid,
          CONCAT_WS(' ',e.address,d.address) AS address,
          COALESCE(p.basic_salary,d.basic_salary)::text AS basic_salary
          FROM public.attendance a JOIN public.employees e ON e.employee_id=a.employee_id
          LEFT JOIN public.employee_salary_defaults d ON d.employee_id=a.employee_id
          LEFT JOIN public.payroll p ON p.employee_id=a.employee_id AND p.period=$1::date
          WHERE a.attendance_date >= $1::date AND a.attendance_date < ($1::date+INTERVAL '1 month')
            AND (a.is_submitted OR a.ot_authorized OR a.approved_ot_minutes IS NOT NULL OR a.is_public_holiday OR a.is_unpaid)
            AND ($2::text[] IS NULL OR UPPER(TRIM(a.employee_id))=ANY($2::text[]))
          ORDER BY a.employee_id,a.attendance_date`,[start,employeeIds?[...employeeIds]:null]),
        pool.query('SELECT id,name FROM public.branches')]);
      const branches=Object.fromEntries(branchRows.rows.map(b=>[key(b.id),b.name==='SUNGAI PETANI'?'SP-EDAR':b.name]));
      if(branchId&&!Object.hasOwn(branches,key(branchId)))return res.status(404).json({ok:false,message:'Branch not found.'});
      const reports=buildApprovedOtReport(source.rows,{year,month,branchId,staffScope:scope,employeeIds});
      const payload={format:'pdf',view:'ot-summary',year,month,reports,branchLabel:branchId?branches[key(branchId)]:'All branches'};
      if(format==='pdf'){const bytes=await renderExport(payload);return res.json({ok:true,file_base64:bytes.toString('base64')});}
      return res.json({ok:true,year,month,reports,branchLabel:payload.branchLabel});
    }catch(error){console.error('APPROVED OT REPORT ERROR:',error.message);return res.status(503).json({ok:false,message:'Unable to load approved OT report.'});}
  });
}
