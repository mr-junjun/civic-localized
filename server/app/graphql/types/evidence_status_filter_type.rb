module Types
  class EvidenceStatusFilterType < Types::BaseEnum
    value "ACCEPTED", value: "ACCEPTED"
    value "SUBMITTED", value: "SUBMITTED"
    value "REJECTED", value: "REJECTED"
    value "NON_REJECTED"
    value "ALL"
  end
end
