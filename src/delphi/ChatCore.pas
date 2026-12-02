program ChatCore;

uses
  SysUtils, fpjson, jsonparser;

function Field(const Value: TJSONObject; const Name: string): TJSONData;
begin
  Result := Value.Find(Name);
end;

function StringField(const Value: TJSONObject; const Name: string): UTF8String;
var
  Item: TJSONData;
begin
  Item := Field(Value, Name);
  if (Item = nil) or (Item.JSONType <> jtString) then
    Exit('');
  Result := Item.AsString;
end;

function IntegerField(const Value: TJSONObject; const Name: string; DefaultValue: Integer): Integer;
var
  Item: TJSONData;
begin
  Item := Field(Value, Name);
  if (Item = nil) or (Item.JSONType <> jtNumber) then
    Exit(DefaultValue);
  Result := Item.AsInteger;
end;

function ArrayField(const Value: TJSONObject; const Name: string): TJSONArray;
var
  Item: TJSONData;
begin
  Item := Field(Value, Name);
  if (Item = nil) or not (Item is TJSONArray) then
    Exit(nil);
  Result := TJSONArray(Item);
end;

function SplitClipText(const Text: UTF8String; MaxBytes: Integer): TJSONArray;
var
  StartOffset, EndOffset, Boundary, Separator, SearchStart,   Index, TextLength: Integer;
  Chunk: UTF8String;
begin
  if MaxBytes < 4 then
    raise Exception.Create('maxBytes must be at least 4 to preserve UTF-8 characters.');

  Result := TJSONArray.Create;
  TextLength := Length(Text);
  if TextLength = 0 then
  begin
    Result.Add('');
    Exit;
  end;

  StartOffset := 0;
  while StartOffset < TextLength do
  begin
    EndOffset := StartOffset + MaxBytes;
    if EndOffset > TextLength then
      EndOffset := TextLength;

    if EndOffset < TextLength then
    begin
      Boundary := EndOffset;
      while (Boundary > StartOffset) and
        ((Ord(Text[Boundary + 1]) and $C0) = $80) do
        Dec(Boundary);

      SearchStart := StartOffset + MaxBytes div 2;
      Separator := -1;
      Index := SearchStart;
      while Index <= Boundary - 2 do
      begin
        if (Text[Index + 1] = #10) and (Text[Index + 2] = #10) then
          Separator := Index;
        Inc(Index);
      end;

      if Separator >= 0 then
        EndOffset := Separator + 2
      else
        EndOffset := Boundary;
    end;

    if EndOffset <= StartOffset then
    begin
      Result.Free;
      raise Exception.Create('Unable to split clip text within the byte limit.');
    end;

    Chunk := Copy(Text, StartOffset + 1, EndOffset - StartOffset);
    Result.Add(Chunk);
    StartOffset := EndOffset;
  end;
end;

function BuildClipPostBodies(const Request: TJSONObject): TJSONArray;
var
  TextParts, Attachments, Group: TJSONArray;
  BodyObject: TJSONObject;
  MaxBytes, MaxAttachments, AttachmentGroupCount, PartCount: Integer;
  PartIndex, AttachmentIndex, AttachmentStart, AttachmentEnd: Integer;
  TextValue: UTF8String;
begin
  MaxBytes := IntegerField(Request, 'maxBytes', 24000);
  MaxAttachments := IntegerField(Request, 'maxAttachments', 20);
  if MaxAttachments < 1 then
    raise Exception.Create('maxAttachments must be positive.');

  Attachments := ArrayField(Request, 'uploadedAttachments');
  if Attachments = nil then
    raise Exception.Create('uploadedAttachments must be an array.');

  TextParts := SplitClipText(StringField(Request, 'clipMessage'), MaxBytes);
  try
    AttachmentGroupCount := (Attachments.Count + MaxAttachments - 1) div MaxAttachments;
    PartCount := TextParts.Count;
    if AttachmentGroupCount > PartCount then
      PartCount := AttachmentGroupCount;
    if PartCount < 1 then
      PartCount := 1;

    Result := TJSONArray.Create;
    try
      for PartIndex := 0 to PartCount - 1 do
      begin
        if PartIndex < TextParts.Count then
          TextValue := TextParts[PartIndex].AsString
        else
          TextValue := '';

        if PartCount > 1 then
          TextValue := UTF8String('Clip part ' + IntToStr(PartIndex + 1) +
            '/' + IntToStr(PartCount) + #10) + TextValue;

        if TextValue = '' then
          TextValue := UTF8String('Additional clipped images (part ' +
            IntToStr(PartIndex + 1) + '/' + IntToStr(PartCount) + ')');

        BodyObject := TJSONObject.Create;
        BodyObject.Add('text', TextValue);

        if PartIndex < AttachmentGroupCount then
        begin
          AttachmentStart := PartIndex * MaxAttachments;
          AttachmentEnd := AttachmentStart + MaxAttachments;
          if AttachmentEnd > Attachments.Count then
            AttachmentEnd := Attachments.Count;
          Group := TJSONArray.Create;
          for AttachmentIndex := AttachmentStart to AttachmentEnd - 1 do
            Group.Add(Attachments[AttachmentIndex].Clone);
          BodyObject.Add('attachment', Group);
        end;

        Result.Add(BodyObject);
      end;
    except
      Result.Free;
      raise;
    end;
  finally
    TextParts.Free;
  end;
end;

var
  InputLine: UTF8String;
  RequestData, Chunks: TJSONData;
  RequestObject, OutputObject: TJSONObject;
  Operation, OutputField: UTF8String;
  MaxBytes: Integer;
begin
  try
    SetTextCodePage(Input, CP_UTF8);
    SetTextCodePage(Output, CP_UTF8);
    SetTextCodePage(ErrOutput, CP_UTF8);
    SetMultiByteConversionCodePage(CP_UTF8);
    if EOF(Input) then
      raise Exception.Create('A JSON request is required.');
    ReadLn(InputLine);
    RequestData := GetJSON(InputLine);
    try
      if not (RequestData is TJSONObject) then
        raise Exception.Create('The request must be a JSON object.');
      RequestObject := TJSONObject(RequestData);
      Operation := StringField(RequestObject, 'operation');
      if Operation = 'splitClipText' then
      begin
        MaxBytes := IntegerField(RequestObject, 'maxBytes', 24000);
        Chunks := SplitClipText(
          StringField(RequestObject, 'text'),
          MaxBytes
        );
        OutputField := 'chunks';
      end
      else if Operation = 'buildClipPostBodies' then
      begin
        Chunks := BuildClipPostBodies(RequestObject);
        OutputField := 'bodies';
      end
      else
        raise Exception.Create('Unsupported operation.');

      try
        OutputObject := TJSONObject.Create;
        OutputObject.Add(OutputField, Chunks);
        WriteLn(OutputObject.AsJSON);
        OutputObject.Free;
      except
        Chunks.Free;
        raise;
      end;
    finally
      RequestData.Free;
    end;
  except
    on Error: Exception do
    begin
      WriteLn(ErrOutput, Error.Message);
      Halt(1);
    end;
  end;
end.
