# Export 3rd party drivers
# Rename driver folders to a human readable mode
# Sort everything by class
# Printer drivers are excluded by default (inf-file names have been changed automatically)
# Derived from Petri Paavola Export_Drivers script https://github.com/petripaavola/Windows/blob/master/driverManagement/Export_drivers.ps1
# V3 2026

# ####################
# SCRIPT CONFIGURATION
# ####################

# Use BackupFolderPath value to set a backup folder, existing or not: it will be created if needed.
# Example: $BackupFolderPath = "E:\Backup"
# Example: $BackupFolderPath = "$PSScriptRoot\DriversBackup"
# Leave "notset" (default setting) to paste a path, browse to folder, and/or create new backup folder through the explorer style folder browser.
# Browsing starts at script folder. To customize root folder, you can edit fsd.InitialDirectory value.
$BackupFolderPath = "notset"

# Script exit behavior.
# Set value to 0 to exit the script without asking for user input.
# Set value to 1 (default setting) to ask for user input before exiting when the backup folder is chosen in the browser,
# and to exit without asking when BackupFolderPath is set above.
# Set value to 2 to always ask for user input before exiting.
$PromptBeforeExitMode = 1

# Choose between replacing or updating drivers in backup folder, useful if you want to periodically backup your drivers, and replace with new clean backup.
# Set below value to 0 to UPDATE backup folder and add new drivers.
# Set below value to 1 to REPLACE drivers in backup folder with the new backup (default setting).
# BEWARE setting value to 1 will remove every folder containing an inf-file found in the backup folder (the previous backup), once the new export succeeded.
$ReplaceExistingBackup = 1

# Unused Intel system drivers (class System, no existing device) are (usually) obsolete ones.
# If you want to withdraw them from backup, set below value to 1 (default setting).
# If you want to backup them anyway, set value to 0.
# Only drivers exported by the current run are filtered: with ReplaceExistingBackup set to 0, Intel drivers already present in the backup folder are kept.
$RemoveUnusedIntelSystemDrivers = 1

# Unused Intel network drivers (class Net, no existing device) are (usually) obsolete ones.
# If you want to withdraw them from backup, set below value to 1 (default setting).
# If you want to backup them anyway, set value to 0.
$RemoveUnusedIntelNetworkDrivers = 1

# ###########################
# END OF SCRIPT CONFIGURATION
# ###########################

# Check user variables.
foreach ($ZeroOrOneSettingName in 'ReplaceExistingBackup', 'RemoveUnusedIntelSystemDrivers', 'RemoveUnusedIntelNetworkDrivers') {
	if ((Get-Variable -Name $ZeroOrOneSettingName -ValueOnly) -notin 0, 1) {
		Write-Host "Wrong value for $ZeroOrOneSettingName, use 0 or 1."
		Write-Host "Edit the value and run the script again."
		Start-Sleep -m 2500
		Exit 1
	}
}
If (($PromptBeforeExitMode -ne 0) -and ($PromptBeforeExitMode -ne 1) -and ($PromptBeforeExitMode -ne 2)) {
	Write-Host "Wrong value for PromptBeforeExitMode, use 0, 1 or 2."
	Write-Host "Edit the value and run the script again."
	Start-Sleep -m 2500
	Exit 1
}

# Show the error and wait for a key before the window closes, if the script is stopped by an unexpected error
trap {
	Write-Host "`nScript stopped, line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -ForegroundColor Red
	if ($PromptBeforeExitMode -ne 0) {
		Write-Host "Press any key to exit..." -NoNewline
		$host.UI.RawUI.ReadKey("NoEcho,IncludeKeyDown") > $null
	}
	Exit 1
}

# Self-elevate the script
if (!([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
	Start-Process PowerShell -Verb RunAs "-NoProfile -ExecutionPolicy Bypass -Command `"cd '$pwd'; & '$PSCommandPath';`"";
	exit;
}

# Choose and set backup folder
if ($BackupFolderPath -eq "notset") {
	Function BuildDialog {
		$sourcecode = @"
		using System;
		using System.Windows.Forms;
		using System.Reflection;
		namespace FolderSelect
		{
			public class FolderSelectDialog
			{
				System.Windows.Forms.OpenFileDialog ofd = null;
				public FolderSelectDialog()
				{
					ofd = new System.Windows.Forms.OpenFileDialog();
					ofd.Filter = "Folders|\n";
					ofd.AddExtension = false;
					ofd.CheckFileExists = false;
					ofd.DereferenceLinks = true;
					ofd.Multiselect = false;
				}
				public string InitialDirectory
				{
					get { return ofd.InitialDirectory; }
					set { ofd.InitialDirectory = value == null || value.Length == 0 ? Environment.CurrentDirectory : value; }
				}
				public string Title
				{
					get { return ofd.Title; }
					set { ofd.Title = value == null ? "Select a folder" : value; }
				}
				public string FileName
				{
					get { return ofd.FileName; }
				}
				public bool ShowDialog()
				{
					return ShowDialog(IntPtr.Zero);
				}
				public bool ShowDialog(IntPtr hWndOwner)
				{
					bool flag = false;
					if (Environment.OSVersion.Version.Major >= 6)
					{
						var r = new Reflector("System.Windows.Forms");
						uint num = 0;
						Type typeIFileDialog = r.GetType("FileDialogNative.IFileDialog");
						object dialog = r.Call(ofd, "CreateVistaDialog");
						r.Call(ofd, "OnBeforeVistaDialog", dialog);
						uint options = (uint)r.CallAs(typeof(System.Windows.Forms.FileDialog), ofd, "GetOptions");
						options |= (uint)r.GetEnum("FileDialogNative.FOS", "FOS_PICKFOLDERS");
						r.CallAs(typeIFileDialog, dialog, "SetOptions", options);
						object pfde = r.New("FileDialog.VistaDialogEvents", ofd);
						object[] parameters = new object[] { pfde, num };
						r.CallAs2(typeIFileDialog, dialog, "Advise", parameters);
						num = (uint)parameters[1];
						try
						{
							int num2 = (int)r.CallAs(typeIFileDialog, dialog, "Show", hWndOwner);
							flag = 0 == num2;
						}
						finally
						{
							r.CallAs(typeIFileDialog, dialog, "Unadvise", num);
							GC.KeepAlive(pfde);
						}
					}
					else
					{
						var fbd = new FolderBrowserDialog();
						fbd.Description = this.Title;
						fbd.SelectedPath = this.InitialDirectory;
						fbd.ShowNewFolderButton = true;
						if (fbd.ShowDialog(new WindowWrapper(hWndOwner)) != DialogResult.OK) return false;
						ofd.FileName = fbd.SelectedPath;
						flag = true;
					}
					return flag;
				}
			}
			public class WindowWrapper : System.Windows.Forms.IWin32Window
			{
				public WindowWrapper(IntPtr handle)
				{
					_hwnd = handle;
				}
				public IntPtr Handle
				{
					get { return _hwnd; }
				}

				private IntPtr _hwnd;
			}
			public class Reflector
			{
				string m_ns;
				Assembly m_asmb;
				public Reflector(string ns)
					: this(ns, ns)
				{ }
				public Reflector(string an, string ns)
				{
					m_ns = ns;
					m_asmb = null;
					foreach (AssemblyName aN in Assembly.GetExecutingAssembly().GetReferencedAssemblies())
					{
						if (aN.FullName.StartsWith(an))
						{
							m_asmb = Assembly.Load(aN);
							break;
						}
					}
				}
				public Type GetType(string typeName)
				{
					Type type = null;
					string[] names = typeName.Split('.');
					if (names.Length > 0)
						type = m_asmb.GetType(m_ns + "." + names[0]);

					for (int i = 1; i < names.Length; ++i) {
						type = type.GetNestedType(names[i], BindingFlags.NonPublic);
					}
					return type;
				}
				public object New(string name, params object[] parameters)
				{
					Type type = GetType(name);
					ConstructorInfo[] ctorInfos = type.GetConstructors();
					foreach (ConstructorInfo ci in ctorInfos) {
						try {
							return ci.Invoke(parameters);
						} catch { }
					}
					return null;
				}
				public object Call(object obj, string func, params object[] parameters)
				{
					return Call2(obj, func, parameters);
				}
				public object Call2(object obj, string func, object[] parameters)
				{
					return CallAs2(obj.GetType(), obj, func, parameters);
				}
				public object CallAs(Type type, object obj, string func, params object[] parameters)
				{
					return CallAs2(type, obj, func, parameters);
				}
				public object CallAs2(Type type, object obj, string func, object[] parameters) {
					MethodInfo methInfo = type.GetMethod(func, BindingFlags.Instance | BindingFlags.Public | BindingFlags.NonPublic);
					return methInfo.Invoke(obj, parameters);
				}
				public object Get(object obj, string prop)
				{
					return GetAs(obj.GetType(), obj, prop);
				}
				public object GetAs(Type type, object obj, string prop) {
					PropertyInfo propInfo = type.GetProperty(prop, BindingFlags.Instance | BindingFlags.Public | BindingFlags.NonPublic);
					return propInfo.GetValue(obj, null);
				}
				public object GetEnum(string typeName, string name) {
					Type type = GetType(typeName);
					FieldInfo fieldInfo = type.GetField(name);
					return fieldInfo.GetValue(null);
				}
			}
		}
"@ # THIS IS A CRITICAL LINE
		$assemblies = ('System.Windows.Forms', 'System.Reflection')
		Add-Type -TypeDefinition $sourceCode -ReferencedAssemblies $assemblies -ErrorAction STOP
	} # ENF OF FUNCTION
	cd c: # THIS IS A CRITICAL LINE
	BuildDialog
	$fsd = New-Object FolderSelect.FolderSelectDialog
	$fsd.Title = "Choose or create backup folder";
	$fsd.InitialDirectory = $PSScriptRoot
	$fsd.ShowDialog() | Out-Null
	$BackupFolderPath = $fsd.FileName
	if($BackupFolderPath -eq "") { Exit 0 }
} else {
	# Backup folder set by user: no prompt before exiting, unless PromptBeforeExitMode is 2
	if ($PromptBeforeExitMode -eq 1) { $PromptBeforeExitMode = 0 }
	if (-not (Test-Path -LiteralPath $BackupFolderPath)) { New-Item $BackupFolderPath -ItemType Directory | Out-Null }
}
$BackupFolderPath = (Resolve-Path -LiteralPath $BackupFolderPath).ProviderPath
$UnusedDriversFolderName = 'Drivers without existing device'
$ScriptExitCode = 0

# Remove characters not allowed in folder names, remove (R), and limit the length
function ConvertTo-SafeFolderName ([string]$Name, [int]$MaximumLength) {
	$Name = ($Name -replace '[\\/:*?"<>|\x00-\x1F]', ' ' -replace '\s{2,}', ' ').Replace([string][char]0xAE, '').Trim()
	if ($Name.Length -gt $MaximumLength) { $Name = $Name.Substring(0, $MaximumLength).TrimEnd() }
	$Name
}

# Folders of the previous backup, listed now (before the export) and removed once the new export succeeded
$OldDriverFolders = @()
if ($ReplaceExistingBackup -eq 1) {
	$OldDriverFolders = @(Get-ChildItem -LiteralPath $BackupFolderPath -Recurse -File | Where-Object { ($_.Extension -eq ".inf") -or ($_.Extension -eq ".inf_DO_NOT_IMPORT") } | Select-Object -ExpandProperty DirectoryName -Unique)
}

$BackupDurationStopwatch = [Diagnostics.Stopwatch]::StartNew()
# Export Drivers: dism.exe runs in the background while the driver list and the device names are read
Write-Host "Exporting drivers to `"$BackupFolderPath`"..."
$DismDestinationArgument = $BackupFolderPath
if ($DismDestinationArgument.EndsWith('\')) { $DismDestinationArgument += '\' }
$DismProcess = Start-Process -FilePath dism.exe -ArgumentList '/Online', '/Export-Driver', "/Destination:`"$DismDestinationArgument`"" -NoNewWindow -PassThru
$null = $DismProcess.Handle
Write-Host "Reading driver list and device names while the export runs..."
$ThirdPartyDrivers = Get-WindowsDriver -Online

# Device names indexed by inf-file name: first non-empty value found for each inf-file
$FirstDeviceNameByInfName = @{}
$FirstDeviceDescriptionByInfName = @{}
foreach ($SignedDriver in (Get-WmiObject Win32_PnPSignedDriver)) {
	$SignedDriverInfName = $SignedDriver.InfName
	if (-not $SignedDriverInfName) { continue }
	if ($SignedDriver.DeviceName -and -not $FirstDeviceNameByInfName.ContainsKey($SignedDriverInfName)) {
		$FirstDeviceNameByInfName[$SignedDriverInfName] = $SignedDriver.DeviceName
	}
	if ($SignedDriver.DeviceDescription -and -not $FirstDeviceDescriptionByInfName.ContainsKey($SignedDriverInfName)) {
		$FirstDeviceDescriptionByInfName[$SignedDriverInfName] = $SignedDriver.DeviceDescription
	}
}

$DismProcess.WaitForExit()
$ExportSucceeded = ($DismProcess.ExitCode -eq 0)
if (-not $ExportSucceeded) {
	Write-Host "`nDism export failed (exit code $($DismProcess.ExitCode)): previous backup not removed, nothing sorted." -ForegroundColor Red
	$ScriptExitCode = 1
} else {
	# Remove drivers from previous backup
	if ($OldDriverFolders.Count -ne 0) {
		Write-Host "`nRemoving old drivers from backup folder..." -NoNewline
		foreach ($OldDriverFolder in $OldDriverFolders) {
			# Never remove the backup folder itself (inf-file stored directly in it): it contains the new export
			if ($OldDriverFolder.TrimEnd('\') -eq $BackupFolderPath.TrimEnd('\')) { continue }
			if (Test-Path -LiteralPath $OldDriverFolder) { Remove-Item -LiteralPath $OldDriverFolder -Force -Recurse }
		}
		Write-Host "Done" -ForegroundColor Green
	}

	# Sorting drivers
	Write-Host "`nSorting drivers..."

	$SortedDriverCount = 0
	$RemovedIntelDriverCount = 0
	foreach ($Driver in $ThirdPartyDrivers) {
		# Dism exports each driver to a folder named like the driver store folder
		$InfFileName = [IO.Path]::GetFileName($Driver.OriginalFileName)
		$ExportedDriverFolder = Join-Path $BackupFolderPath ([IO.Path]::GetFileName([IO.Path]::GetDirectoryName($Driver.OriginalFileName)))
		if (-not (Test-Path -LiteralPath $ExportedDriverFolder)) {
			Write-Host "Exported folder not found, driver skipped: $ExportedDriverFolder" -ForegroundColor Yellow
			continue
		}

		# Driver folder "human" name: device name, then device description, with the oem??.inf name, then with the original inf-file name
		$DriverFolderName = $FirstDeviceNameByInfName[$Driver.Driver]
		if (-not $DriverFolderName) { $DriverFolderName = $FirstDeviceDescriptionByInfName[$Driver.Driver] }
		if (-not $DriverFolderName) { $DriverFolderName = $FirstDeviceDescriptionByInfName[$InfFileName] }

		# No device uses this driver: folder name is the inf-file name.
		# Usually these drivers are not needed because there are no devices for these drivers.
		# However, there might be devices which will activate later on so they will need driver installed to Windows.
		# Example is SD-card reader device which exist only when SD-card is inserted.
		$HasNoDevice = -not $DriverFolderName
		if ($HasNoDevice) { $DriverFolderName = $InfFileName }

		# Unused Intel system and network drivers: removed instead of sorted
		if ($HasNoDevice -and (($Driver.ClassName -eq 'System' -and $RemoveUnusedIntelSystemDrivers -eq 1) -or ($Driver.ClassName -eq 'Net' -and $RemoveUnusedIntelNetworkDrivers -eq 1))) {
			$InfFilePath = Join-Path $ExportedDriverFolder $InfFileName
			if ((Test-Path -LiteralPath $InfFilePath) -and (Select-String -LiteralPath $InfFilePath -Pattern '^\s*Provider\s*=\s*%INTEL%\s*(;.*)?$' -Quiet)) {
				Remove-Item -LiteralPath $ExportedDriverFolder -Force -Recurse
				$RemovedIntelDriverCount++
				continue
			}
		}

		$DeviceCategory = $Driver.ClassDescription
		if (-not $DeviceCategory) { $DeviceCategory = $Driver.ClassName }
		$DriverFolderName = ConvertTo-SafeFolderName $DriverFolderName 70
		$DeviceCategory = ConvertTo-SafeFolderName $DeviceCategory 50
		if (-not $DriverFolderName) { $DriverFolderName = $InfFileName }
		if (-not $DeviceCategory) { $DeviceCategory = 'Unclassified' }

		# Printer drivers should not be needed
		$IsPrinterDriver = ($Driver.ClassName -eq 'Printer')
		if ($HasNoDevice -or $IsPrinterDriver) {
			$CategoryFolder = Join-Path (Join-Path $BackupFolderPath $UnusedDriversFolderName) $DeviceCategory
		} else {
			$CategoryFolder = Join-Path $BackupFolderPath $DeviceCategory
		}
		$DriverTargetFolder = Join-Path $CategoryFolder "$DriverFolderName $($Driver.Version)"

		[void][IO.Directory]::CreateDirectory($CategoryFolder)
		if (-not (Test-Path -LiteralPath $DriverTargetFolder)) {
			# Move the whole driver folder in one operation
			Move-Item -LiteralPath $ExportedDriverFolder -Destination $DriverTargetFolder
		} else {
			# Folder already exists (update of an existing backup, or same name and version): merge the files
			Copy-Item -Path (Join-Path $ExportedDriverFolder '*') -Destination $DriverTargetFolder -Recurse -Force
			Remove-Item -LiteralPath $ExportedDriverFolder -Force -Recurse
		}

		# Rename Printer inf-files so they won't be installed
		if ($IsPrinterDriver) {
			Get-ChildItem -LiteralPath $DriverTargetFolder -Recurse -File | Where-Object { $_.Extension -eq '.inf' } | ForEach-Object { Move-Item -LiteralPath $_.FullName -Destination "$($_.FullName)_DO_NOT_IMPORT" -Force }
		}
		$SortedDriverCount++
	}
	Write-Host "$SortedDriverCount drivers sorted, $RemovedIntelDriverCount unused Intel drivers removed." -ForegroundColor Green

	# Remove any empty folder left
	Get-ChildItem $BackupFolderPath -Recurse -Force -Directory | Sort-Object -Property FullName -Descending | Where-Object { $($_ | Get-ChildItem -Force | Select-Object -First 1).Count -eq 0 } | Remove-Item | out-null
	Write-Host ("`nTotal duration: {0:N1} s" -f $BackupDurationStopwatch.Elapsed.TotalSeconds)
}

# Exiting
if ($PromptBeforeExitMode -ne 0) {
	Write-Host "`nPress any key to exit..." -NoNewline
	$host.UI.RawUI.ReadKey("NoEcho,IncludeKeyDown") > $null
}
Exit $ScriptExitCode
