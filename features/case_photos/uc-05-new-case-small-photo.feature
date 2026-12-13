@UC-05
Feature: UC-05 An editor starts a new case with a photo that is too small
  The size rule applies when a case is created, not only when it is edited.

  Scenario: The case is not created and the form gives the photo's size
    Given I am signed in as an editor
    When I start a new case with the photo "small_200x200.png"
    Then the case is not created
    And I see "is 200x200 pixels. Case photos must be at least 250x250 pixels"
