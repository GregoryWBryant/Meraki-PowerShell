function Get-MerakiWANs {
    <#
    .SYNOPSIS
        Retrieves WAN information from Meraki networks.

    .DESCRIPTION
        This function gets Device details for one or all organizations within your Meraki dashboard.
        You can choose to retrieve data for a specific organization or all organizations at once.
        The results can be displayed in the console or saved as CSV files.

    .PARAMETER ShowOutPut
        If specified, displays the information in the console using Out-GridView.

    .PARAMETER NoSave
        If specified, does not save the information to CSV files, instead shows in the console using Out-GridView.

    .PARAMETER All
        If specified, fetches WAN data from all organizations. Otherwise, prompts for selection.

    .PARAMETER Company
        If specified, fetches WAN data from all organizations that match the pattern of the name provided.

    .EXAMPLE
        Get-MerakiWANs

        Fetches WAN data for a single organization (prompts for selection) and saves it to csv.

    .EXAMPLE
        Get-MerakiWANs -All

        Fetches WAN data for all organizations and saves it to csv.

    .EXAMPLE
        Get-MerakiWANs -Company "Contoso" -ShowOutput

        Fetches WAN data for any company with Contoso in the organization's name and displays it.

    .NOTES
        This function requires that you have ran Initialize-MerakiAPI and provided an API Key
        Ensure your API key has the necessary permissions to access organization and network data.

    #>

    param (
        [switch]$ShowOutPut,
        [switch]$NoSave,
        [switch]$All,
        [String]$Company = $null
    )

    # Setup Variables
    $AllWANs = @()
    $InfoType = "WANs"

    if ($All) {
        $Organizations = Get-MerakiOrganizations -All
        $SaveLocation = ($SaveFolderPath + "\AllOrgs")
    } elseif ($Company) {
        # If -Company "Company Name" Get companies that match
        $Organizations = Get-MerakiOrganizations -Company $Company
        if ($null -eq $Organizations) {
            # Exit if no companies found
            Write-Host "No Companies found matching: $Company"
            Write-Host "Exiting"
            return
        }
        $SaveLocation = ($SaveFolderPath + "\" + $Company)
    } else {
        $Organizations = Get-MerakiOrganizations
        $SaveLocation = ($SaveFolderPath + "\" + $Organizations.Name)
        }

    if ($global:OrgErrorStatus -ne "Good") {
        Write-Host $global:OrgErrorStatus
        return
    }

    foreach ($Organization in $Organizations) {

        Write-Host ("Collecting $InfoType from: " + $Organization.Name)
        $NetworksURI = ($OrganizationURI + $Organization.id + "/networks")
        $NetworkNames = @{}
        try {
            $Networks = Invoke-RestMethod -Method Get -Uri $NetworksURI -Headers $Header
            foreach ($Network in $Networks) { $NetworkNames[$Network.id] = $Network.name }
        } catch {
            Write-Warning ("Network lookup failed for {0}: {1}" -f $Organization.Name, $_.Exception.Message)
        }

        $Devices = @()
        try {
            $OrgDevices = Invoke-RestMethod -Method Get -Uri ($OrganizationURI + $Organization.id + "/devices?perPage=1000") -Headers $Header
            $Devices = $OrgDevices | Where-Object { $_.productType -eq "appliance" }
        } catch {
            Write-Warning ("Device lookup failed for {0}: {1}" -f $Organization.Name, $_.Exception.Message)
        }

        foreach ($MX in $Devices) {

            $WANURI = "https://api.meraki.com/api/v1/devices/" + $MX.serial + "/appliance/uplinks/settings"
            $Settings = $null
            try {
                $Settings = Invoke-RestMethod -Method Get -Uri $WANURI -Headers $Header
            } catch {
                Write-Warning ("Uplink settings failed for {0} ({1}): {2}" -f $MX.serial, $MX.model, $_.Exception.Message)
                continue
            }

            if (-not $Settings.interfaces) { continue }

            foreach ($interfaceName in ($Settings.interfaces.PSObject.Properties.Name | Sort-Object)) {

                $Configured = $Settings.interfaces.$interfaceName

                $NewWAN = [PSCustomObject]@{
                    Organization   = $Organization.Name
                    NetworkName    = $NetworkNames[$MX.networkId]
                    DeviceName     = $MX.name
                    Model          = $MX.model
                    Serial         = $MX.serial
                    Interface      = $interfaceName
                    Enabled        = $Configured.enabled
                    AssignmentType = $Configured.svis.ipv4.assignmentMode
                    Address        = $Configured.svis.ipv4.address
                    Gateway        = $Configured.svis.ipv4.gateway
                    NameServers    = $Configured.svis.ipv4.nameservers.addresses -join ", "
                }

                $AllWANs += $NewWAN
            }
        }
    }

    if (($ShowOutPut) -or ($NoSave)) {
        $AllWANs | Out-GridView
    }

    if ((!$NoSave)) {
        Write-Host ("Saving $InfoType information to: " + ($SaveLocation + "-" + ($InfoType -replace " ","-") + ".csv"))
        $AllWANs | Export-Csv -Path ($SaveLocation + "-" + ($InfoType -replace " ","-") + ".csv") -NoTypeInformation
    }
}
