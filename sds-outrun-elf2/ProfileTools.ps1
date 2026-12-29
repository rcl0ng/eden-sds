function Read-Profile([string]$Path) {
    $doc = New-Object System.Xml.XmlDocument
    $doc.XmlResolver = $null
    $doc.Load($Path)
    if ($doc.DocumentElement.Name -ne 'GameProfile') { throw "Unexpected profile root in $Path" }
    return ,$doc
}

function Set-ChildText($Parent, [string]$Name, [string]$Value) {
    $child = $Parent.SelectSingleNode($Name)
    if (!$child) {
        $child = $Parent.OwnerDocument.CreateElement($Name)
        [void]$Parent.AppendChild($child)
    }
    $child.InnerText = $Value
}

function Get-Buttons($Doc) {
    $Doc.SelectNodes('/GameProfile/JoystickButtons/JoystickButtons[InputMapping]')
}

function Set-ServiceButtons($Doc, [string]$Label, $Report) {
    $inputApi = $Doc.SelectSingleNode("/GameProfile/ConfigValues/FieldInformation[FieldName='Input API']/FieldValue")
    if ($inputApi -and $inputApi.InnerText -ne 'XInput') {
        [void]$Report.Add("$Label skipped: Input API is $($inputApi.InnerText)")
        return $false
    }
    $buttons = @(Get-Buttons $Doc)
    $roles = @{}
    foreach ($button in $buttons) {
        $name = [string]$button.ButtonName
        $map = [string]$button.InputMapping
        if ($map -match '^Test(?:Menu|Switch|Button)?1?$' -or $name -match '^(?:P1 )?Test(?: Menu| Switch| Button| Mode)?$') {
            $roles[$button] = 64
        } elseif ($map -match '^Service(?:Switch|Button)?[12]?$' -or $name -match '^(?:P[12] )?Service(?: Credit| Switch| Button)?(?: [12])?$') {
            $roles[$button] = 128
        }
    }
    $changed = $false
    foreach ($code in 64,128) {
        $targets = @($buttons | Where-Object { $roles[$_] -eq $code })
        if (!$targets.Count) {
            [void]$Report.Add("$Label missing action for stick click $code")
            continue
        }
        # On a cabinet with both Service 1 and Service 2, use the primary service input.
        $primary = if ($code -eq 128) { $targets | Where-Object { $_.InputMapping -in 'Service','Service1' } | Select-Object -First 1 }
        $button = if ($primary) { $primary } else { $targets[0] }
        $name = if ($code -eq 64) { 'LeftThumb' } else { 'RightThumb' }
        $binding = $Doc.CreateElement('XInputButton')
        foreach ($flag in 'IsLeftThumbX','IsRightThumbX','IsLeftThumbY','IsRightThumbY','IsAxisMinus','IsLeftTrigger','IsRightTrigger') {
            Set-ChildText $binding $flag 'false'
        }
        Set-ChildText $binding 'ButtonCode' ([string]$code)
        Set-ChildText $binding 'IsButton' 'true'
        Set-ChildText $binding 'ButtonIndex' '0'
        Set-ChildText $binding 'XInputIndex' '0'
        $old = $button.SelectSingleNode('XInputButton')
        if (!$old -or $old.OuterXml -cne $binding.OuterXml) {
            if ($old) { [void]$button.ReplaceChild($binding,$old) } else { [void]$button.InsertAfter($binding,$button.SelectSingleNode('ButtonName')) }
            $changed = $true
        }
        foreach ($key in 'BindNameXi','BindName') {
            $node = $button.SelectSingleNode($key)
            $expected = "Input Device 0 $name"
            if (!$node -or $node.InnerText -cne $expected) {
                Set-ChildText $button $key $expected
                $changed = $true
            }
        }
        # Preserve gameplay binds and flag any double assignment for review.
        foreach ($other in $buttons) {
            if ([object]::ReferenceEquals($other,$button)) { continue }
            $otherBinding = $other.SelectSingleNode('XInputButton[IsButton="true"]/ButtonCode')
            $mask = 0
            if ($otherBinding -and [int]::TryParse($otherBinding.InnerText,[ref]$mask) -and ($mask -band $code)) {
                [void]$Report.Add("$Label overlap: $name also bound to $($other.ButtonName)")
            }
        }
    }
    return $changed
}

function Convert-OutRunProfile($Template, $Old, [int]$Seat) {
    $doc = $Template.CloneNode($true)
    Set-ChildText $doc.DocumentElement 'ProfileName' 'or2spdlxelf2'
    Set-ChildText $doc.DocumentElement 'GamePath' ([string]$Old.GameProfile.GamePath)
    foreach ($field in $doc.SelectNodes('/GameProfile/ConfigValues/FieldInformation')) {
        $name = [string]$field.FieldName
        $value = $field.SelectSingleNode('FieldValue')
        if (!$value) { continue }
        $match = $Old.SelectNodes('/GameProfile/ConfigValues/FieldInformation') |
            Where-Object { $_.FieldName -eq $name -and $_.CategoryName -eq $field.CategoryName } |
            Select-Object -First 1
        if ($match) {
            $options = @($field.SelectNodes('FieldOptions/string') | ForEach-Object InnerText)
            if (!$options.Count -or $options -contains [string]$match.FieldValue) { $value.InnerText = [string]$match.FieldValue }
        }
        switch ($name) {
            'Input API' { $value.InnerText = 'XInput' }
            'DisplayMode' { $value.InnerText = 'Windowed' }
            'Resolution Width' { $value.InnerText = '1920' }
            'Resolution Height' { $value.InnerText = '1080' }
            'Dhcp' { $value.InnerText = '0' }
            'Ip' { $value.InnerText = "127.0.0.$($Seat+1)" }
            'Mask' { $value.InnerText = '255.0.0.0' }
            'Gateway' { $value.InnerText = '127.0.0.1' }
        }
    }
    $oldButtons = @(Get-Buttons $Old)
    foreach ($button in (Get-Buttons $doc)) {
        $name = ([string]$button.ButtonName) -replace '^Player 1 ', ''
        $match = $oldButtons | Where-Object {
            (($_.ButtonName -replace '^Player 1 ', '') -eq $name) -and $_.InputMapping -eq $button.InputMapping
        } | Select-Object -First 1
        if (!$match) { continue }
        foreach ($key in 'XInputButton','BindNameXi','BindName') {
            $source = $match.SelectSingleNode($key)
            if (!$source) { continue }
            $copy = $doc.ImportNode($source,$true)
            $target = $button.SelectSingleNode($key)
            if ($target) { [void]$button.ReplaceChild($copy,$target) } else { [void]$button.AppendChild($copy) }
        }
        $index = $button.SelectSingleNode('XInputButton/XInputIndex')
        if ($index) { $index.InnerText = '0' }
        foreach ($key in 'BindNameXi','BindName') {
            $label = $button.SelectSingleNode($key)
            if ($label) { $label.InnerText = $label.InnerText -replace 'Input Device\s+\d+', 'Input Device 0' }
        }
    }
    return ,$doc
}

function Get-XmlBytes($Doc) {
    $stream = New-Object IO.MemoryStream
    try { $Doc.Save($stream); return ,($stream.ToArray()) }
    finally { $stream.Dispose() }
}
