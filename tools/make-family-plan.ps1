# Builds a job's executive plan from the master resume of its job type (family), so every tailored leadership
# resume starts from the style that fits the posting (PMO, program, change, AI, agile).
#
#   powershell -NoProfile -File tools/make-family-plan.ps1 -Job jobs/<job> [-Pillars jobs/<job>.pillars.json] [-Family pmo]
#
# 1. The family comes from -Family, else jobs/<job>.lane.json (an agent or user decision), else jobs/<job>.family.json
#    (tools/classify-family.ps1), else config default_family.
# 2. The family's master_plan (config/job-families.json) is copied as the base: headline, summary, strengths line,
#    role_headers and every block's pillars and bullet actions.
# 3. If a pillars file from the resume-executive-editor exists, each block it rewrote replaces the master's pillars:
#    bullets in its sources become fold, bullets it dropped become cut, and any other bullet of that block becomes cut
#    with a note. Its optional "overrides" object may replace headline, summary_bullets, technologies and
#    technologies_label. Blocks it did not rewrite keep the master's wording.
# 4. Writes jobs/<job>.resume-plan.exec.json (or -Out). tools/build-resume.ps1 then checks every fact as usual.
# A platform (IC lane) family is refused: IC jobs use resume-tailor with the systems-building posture.
param(
    [Parameter(Mandatory = $true)][string]$Job,
    [string]$Pillars,
    [string]$Family,
    [string]$Out,
    [string]$Root
)
$ErrorActionPreference = 'Stop'
if (-not $Root) { $Root = Split-Path -Parent $PSScriptRoot }
function Get-FullPath([string]$p) { if ([System.IO.Path]::IsPathRooted($p)) { return $p } return (Join-Path $Root $p) }
function Set-Prop($o, [string]$n, $v) { if ($o.PSObject.Properties.Name -contains $n) { $o.$n = $v } else { $o | Add-Member -NotePropertyName $n -NotePropertyValue $v } }
function Read-JsonFile([string]$p) { return (Get-Content -LiteralPath $p -Raw -Encoding UTF8 | ConvertFrom-Json) }

$jobBase = (Get-FullPath $Job) -replace '\.md$', ''
$jobRel = ($jobBase.Substring($Root.Length).TrimStart('\') -replace '\\', '/')
if (-not (Test-Path -LiteralPath "$jobBase.md")) { throw "No posting at $jobRel.md" }
function Get-FamilyConfigPath([string]$r) { $p = Join-Path $r 'config\job-families.json'; if (-not (Test-Path -LiteralPath $p)) { $p = Join-Path $r 'templates\config\job-families.json' }; return $p }
$cfg = Read-JsonFile (Get-FamilyConfigPath $Root)

$famSource = 'parameter'
if (-not $Family) {
    if (Test-Path -LiteralPath "$jobBase.lane.json") { $lj = Read-JsonFile "$jobBase.lane.json"; if ($lj.family) { $Family = "$($lj.family)"; $famSource = "lane file ($($lj.family_source))" } }
}
if (-not $Family -and (Test-Path -LiteralPath "$jobBase.family.json")) { $Family = "$((Read-JsonFile "$jobBase.family.json").family)"; $famSource = 'rules (family file)' }
if (-not $Family) { $Family = "$($cfg.default_family)"; $famSource = 'config default' }
$fam = $cfg.families.$Family
if (-not $fam) { throw "Unknown family '$Family'. Known: $(@($cfg.families.PSObject.Properties.Name) -join ', ')" }
if ("$($fam.lane)" -eq 'ic') { throw "Family '$Family' is the IC lane: use resume-tailor with the systems-building posture, not a leadership master." }

# No master for this type yet: fall back to the resume-tailor's plan for this job, or stop and say how to make one.
$basePlan = "$($fam.master_plan)"
if (-not $basePlan -or -not (Test-Path -LiteralPath (Get-FullPath $basePlan))) {
    if (Test-Path -LiteralPath "$jobBase.resume-plan.json") {
        $basePlan = "$jobRel.resume-plan.json"
        Write-Host "No master resume is set for job type '$Family' in config/job-families.json; starting from the tailor's plan $basePlan instead."
        Write-Host "Run /positioning-check and build a master for this type so every $Family job starts from it."
    } else {
        throw "No master resume is set for job type '$Family' (config/job-families.json master_plan) and there is no tailor's plan $jobRel.resume-plan.json. Run resume-tailor for this job first, or build a master for this type (see docs/JOB_TYPES_AND_POSITIONING.md)."
    }
}
$plan = Read-JsonFile (Get-FullPath $basePlan)
$notes = @()

if (-not $Pillars -and (Test-Path -LiteralPath "$jobBase.pillars.json")) { $Pillars = "$jobRel.pillars.json" }
if ($Pillars) {
    $pj = Read-JsonFile (Get-FullPath $Pillars)
    foreach ($pb in @($pj.blocks)) {
        $blk = @($plan.blocks | Where-Object { "$($_.block)" -eq "$($pb.block)" })[0]
        if (-not $blk) { $notes += "pillars file block $($pb.block) is not in the master plan; skipped"; continue }
        $newP = @()
        if ($pb.pillars) { foreach ($x in @($pb.pillars)) { $newP += [pscustomobject]@{ label = "$($x.label)"; body = "$($x.body)"; sources = @($x.sources); serves = @($x.serves) } } }
        if ($pb.legacy) { $newP += [pscustomobject]@{ label = ''; body = "$($pb.legacy)"; sources = @($pb.sources); serves = @() } }
        if (-not $newP.Count) { continue }
        $cited = @{}; foreach ($x in $newP) { foreach ($s in @($x.sources)) { $cited["$s"] = $true } }
        $dropped = @{}; foreach ($d in @($pb.dropped)) { if ($d) { $dropped["$($d.id)"] = "$($d.reason)" } }
        foreach ($b in @($blk.bullets)) {
            $id = "$($b.id)"
            if ($cited.ContainsKey($id)) { Set-Prop $b 'action' 'fold'; Set-Prop $b 'reason' 'Folded into a pillar by the executive editor for this posting.' }
            elseif ($dropped.ContainsKey($id)) { Set-Prop $b 'action' 'cut'; Set-Prop $b 'reason' $dropped[$id] }
            else { Set-Prop $b 'action' 'cut'; Set-Prop $b 'reason' 'Not used by the executive editor for this posting.'; $notes += "block $($pb.block): $id was neither cited nor dropped by the editor; set to cut" }
        }
        foreach ($s in $cited.Keys) { if (-not @($blk.bullets | Where-Object { "$($_.id)" -eq $s }).Count) { $blk.bullets += [pscustomobject]@{ id = $s; action = 'fold'; reason = 'Folded into a pillar by the executive editor for this posting.' } } }
        $blk.pillars = $newP
        $notes += "block $($pb.block): $($newP.Count) pillars from the executive editor"
    }
    if ($pj.overrides) {
        foreach ($k in @('headline', 'summary_bullets', 'technologies', 'technologies_label')) {
            if ($pj.overrides.PSObject.Properties.Name -contains $k -and $pj.overrides.$k) {
                if ($plan.PSObject.Properties.Name -contains $k) { $plan.$k = $pj.overrides.$k } else { $plan | Add-Member -NotePropertyName $k -NotePropertyValue $pj.overrides.$k }
                $notes += "override: $k"
            }
        }
    }
}

foreach ($k in @('job_file', 'family', 'base_master', 'base_plan')) { if ($plan.PSObject.Properties.Name -contains $k) { $plan.PSObject.Properties.Remove($k) } }
$plan | Add-Member -NotePropertyName job_file -NotePropertyValue "$jobRel.md"
$plan | Add-Member -NotePropertyName family -NotePropertyValue $Family
$plan | Add-Member -NotePropertyName base_master -NotePropertyValue "$($fam.master)"
$plan | Add-Member -NotePropertyName base_plan -NotePropertyValue $basePlan
if (-not $Out) { $Out = "$jobRel.resume-plan.exec.json" }
$text = $plan | ConvertTo-Json -Depth 20
[System.IO.File]::WriteAllText((Get-FullPath $Out), $text, (New-Object System.Text.UTF8Encoding($false)))
Write-Host "family: $Family ($famSource) -> base plan $basePlan"
foreach ($n in $notes) { Write-Host "  $n" }
Write-Host "Wrote $Out"
