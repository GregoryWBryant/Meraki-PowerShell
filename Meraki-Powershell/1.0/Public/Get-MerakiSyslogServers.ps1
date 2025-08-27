function Get-MerakiSyslogServers {
    <#
    .SYNOPSIS
        Retrieves Meraki organization Syslog server information.

    .DESCRIPTION
        This function fetches details about Syslog servers for one or all organizations within your Meraki dashboard.
        You can choose to retrieve data for a specific organization or all organizations at once. 
        The results can be displayed in the console or saved as a CSV file.

    .PARAMETER ShowOutput
        If specified, displays the Syslog servers information in the console using Out-GridView.

    .PARAMETER NoSave
        If specified, does not save the Syslog servers information to a CSV file, instead shows in the console using Out-GridView.

    .PARAMETER All
        If specified, fetches Syslog serverss from all organizations. Otherwise, prompts for selection.

    .PARAMETER Company
        If specified, fetches Syslog serverss from all organizations that match the pattern of the name provided.

    .EXAMPLE
        Get-MerakiSyslogServers -All

        Fetches Syslog servers data for all organizations and saves it to csv.

    .EXAMPLE
        Get-MerakiSyslogServers

        Fetches Syslog servers data for a single organization (prompts for selection) and saves it to csv.

    .EXAMPLE
        Get-MerakiSyslogServers -ShowOutput

        Fetches Syslog servers data for a single organization (prompts for selection) and displays it in the console using Out-GridView.

    .EXAMPLE
        Get-MerakiSyslogServers -Company "Contoso"

        Fetches Admin data for any company with Contoso in the organization's name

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
    $AllSyslogServers = @()
    $InfoType = "SyslogServers"

    if ($All) {
        $Organizations = Get-MerakiOrganizations -All
        $SaveLocation = ($SaveFolderPath + "\AllOrgs")
    } elseif ($Company) {
        # If -Company "Company Name" Get companies that match
        $Organizations = Get-MerakiOrganizations -Company $Company
        if ($Organizations -eq $null) {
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
        $NetworksURI = ($OrganizationURI + $Organization.id + '/networks')
        try {
            $Networks = Invoke-RestMethod -Method Get -Uri $NetworksURI -Headers $Header -ErrorAction Stop
        } catch {
            $Networks = $null
        }
        foreach ($Network in $Networks) {
            $SyslogServersURL = "https://api.meraki.com/api/v1/networks/" + $Network.id +"/syslogServers"
            try {
                $SyslogServers = Invoke-RestMethod -Method Get -Uri $SyslogServersURL -Headers $Header -ErrorAction SilentlyContinue
                foreach ($SyslogServer in $SyslogServers.servers) {

                    $SyslogServerInformation = [PSCustomObject]@{
                        Organization = $Organization.Name
                        Network = $Network.Name
                        Host = $SyslogServer.Host
                        Port = $SyslogServer.port
                        TransportProtocol = $SyslogServer.transportProtocol
                        Encryption = $SyslogServer.encryption
                        Roles = ($SyslogServer.Roles -join ",")
                        }
                    
                        $AllSyslogServers += $SyslogServerInformation
                    }

                } catch {Write-Output ("No Syslog servers found on network " + $Network.Name )}
            }

        if (($ShowOutPut) -or ($NoSave)) {
            $AllSyslogServers | Out-GridView
        }

        if ((!$NoSave)) {
            Write-Host ("Saving $InfoType informtion to: " + ($SaveLocation + "-" + ($InfoType -replace " ","-") + ".csv"))
            $AllSyslogServers | Export-Csv -Path ($SaveLocation + "-" + ($InfoType -replace " ","-") + ".csv") -NoTypeInformation
        }
    }
}