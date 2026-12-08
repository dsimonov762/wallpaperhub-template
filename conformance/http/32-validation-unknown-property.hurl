# E7 (docs/SERVICE-SPEC.md section 5) for services whose create operation takes JSON: a property that the schema does not
# have is named in errors[] with the code UnknownProperty, and its value never comes back. The entry is picked by its field
# (a filter): a service that stops at the first unknown property answers with one entry, and hurl hands a single match over as a
# string, not as a list, so a check on the list ($.errors[*].code) would depend on how many entries there are.
# Variables: api_url, validation_path, validation_token, de_validation_title, de_unknown_property_message
# (the German text of validation.UnknownProperty with the property name already filled in)
POST {{api_url}}{{validation_path}}
Authorization: Bearer {{validation_token}}
Accept-Language: de
Content-Type: application/json
{"conformance-unknown-field":"conformance-secret-value-7"}
HTTP 400
[Asserts]
header "Content-Type" startsWith "application/problem+json"
header "Content-Language" == "de"
jsonpath "$.type" == "https://wallpaperhub.dev/problems/validation-failed"
jsonpath "$.title" == "{{de_validation_title}}"
jsonpath "$.errors[?(@.field == 'conformance-unknown-field')].code" == "UnknownProperty"
jsonpath "$.errors[?(@.field == 'conformance-unknown-field')].message" == "{{de_unknown_property_message}}"
body not contains "conformance-secret-value-7"
